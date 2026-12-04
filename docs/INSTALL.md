# 安装、首次运行与卸载

## 系统要求

- Apple Silicon Mac（M1 及后续）
- macOS 14.6 或更新（本机在 macOS 27.3 上验证）
- 已安装 Rosetta 2：`/usr/sbin/softwareupdate --install-rosetta --agree-to-license`
- 磁盘空间：环境约 1 GB，游戏下载约 5.2 GB，建议预留 15 GB

## 安装

1. 双击 `SkyPort-<version>.pkg`，按系统提示输入管理员密码（需要写 `/Applications` 与 `/Library`）
2. 安装器会把 `光·遇.app` 放到 `/Applications`，把 Wine 引擎临时放到
   `/Library/Application Support/SkyPort`，随后自动搬到 `~/Games/SkyPort/Engine` 并删除临时副本
3. 安装包**未公证**。若系统提示「无法验证开发者」，到「系统设置 → 隐私与安全性」里
   对这一个安装包选择「仍要打开」，不需要关闭 SIP 或全局安全设置

## 首次运行

1. 打开「光·遇」App，界面会显示四项环境状态
2. 点「启动网易发烧启动器」，等启动器窗口出现（首次约 10–20 秒）
3. 在启动器里自行登录网易账号
4. 在「我的游戏」里选择《光·遇》并下载（由官方启动器完成，约 5.2 GB）

> App 会自动注入兼容钩子（下载链路缓冲、CPU 上报），不需要手动操作。
> 若钩子注入失败，日志区会提示；可退出启动器后重试一次。

## 已知限制

《光·遇》本体在当前版本启动时会被网易的反作弊环境检测拦下，弹出：

```
fmod.dll — A debugger has been found running in your system.
```

点确定后游戏退出。兼容层无法绕过该检测，详见 [COMPAT.md](COMPAT.md)。
启动器本身、登录、下载、更新均正常。

## 文件位置

| 用途 | 路径 |
|---|---|
| App | `/Applications/光·遇.app` |
| 环境 | `~/Games/SkyPort/` |
| Wine 前缀 | `~/Games/SkyPort/Wrapper/prefix/` |
| 网易启动器 | 前缀内 `C:\Program Files\FeverGames\` |
| 游戏 | 前缀内 `C:\FeverApps\sky\` |
| 日志 | `~/Games/SkyPort/Logs/` |
| 诊断包 | `~/Games/SkyPort/Diagnostics/*.zip` |

## 卸载

1. 退出游戏与启动器
2. 删除 `/Applications/光·遇.app`
3. 如需彻底清除：`rm -rf ~/Games/SkyPort`（会删除游戏与环境）
4. 不需要卸载 Rosetta 2 或其他 Wine 环境

## 诊断

App 内点「导出诊断」会生成 `~/Games/SkyPort/Diagnostics/SkyPort-<时间>.zip`，
包含系统信息、引擎版本、前缀状态、日志与崩溃报告。反馈问题时附上该文件。
