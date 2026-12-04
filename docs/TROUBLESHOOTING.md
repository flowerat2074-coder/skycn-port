# 故障排查

先跑 `scripts/diagnose.sh`，把生成的 zip 附在 issue 里。下面按现象索引。

## 启动器窗口无响应 / 卡死

1. 确认不是「后台 App 被系统终止」：`ps aux | grep -i FeverGames`
2. 看 `~/Games/SkyPort/Logs/install.log` 与 `launcher.log`
3. 若是下载过程中卡死，先看下一节（socket 缓冲）
4. 彻底重启 Wine：`WINEPREFIX=~/Games/SkyPort/Wrapper/prefix <engine>/bin/wineserver -k`

## 点下载没反应

- 机理：启动器用 ZeroMQ 走 `127.0.0.1` 与下载器 IPC，macOS 默认 `SO_SNDBUF` 偏小，握手帧被截断。
- 验证：`SKYPORT_LOOPBACK_BUF=1048576` 注入 P1 后重试；对照不注入时是否复现。
- 观察：`lsof -nP -iTCP:127.0.0.1` 看是否有大量 `CLOSE_WAIT`。

## 黑屏 / 黄紫色画面 / 初始化失败

- 先用 `winecfg` 确认没有启用 D3D 覆盖层冲突
- 检查 MoltenVK 环境变量是否被全局代理/启动器污染（`MVK_CONFIG_*`）
- M2 后启用 P2 GPU 身份层；对照关闭层的结果

## 掉帧 / 发热

- 限帧：游戏内或 MoltenVK 参数；M 系列优先 30/60
- 分辨率：Retina 下 2x 渲染开销大，可先用 1600×900 逻辑分辨率
- 关闭其它 Wine 进程后再测

## 中文输入没有候选框

- M3 一期只保证「能提交」，候选框定位是二期
- 确认系统已启用「Apple 拼音」与「ABC」
- 检查是否授予了辅助功能/输入监控权限

## 安装包被 macOS 拦截

- 未公证，属预期行为；按系统提示在「隐私与安全性」中单独放行
- 不要用 `xattr -dr` 全局解隔离
