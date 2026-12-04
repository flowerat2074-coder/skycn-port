# 第三方组件与许可证

SkyPort 自身代码以 MIT 发布。运行时分发的第三方组件：

| 组件 | 版本 | 许可证 | 获取方式 |
|---|---|---|---|
| Wine（Gcenx macOS 构建，staging 11.21，x86_64） | 11.21 | LGPL-2.1-or-later | `scripts/fetch-engine.sh` 从上游 Release 下载；源码见 https://github.com/wine-mirror/wine |
| MoltenVK（随 Gcenx 构建分发） | 随引擎 | Apache-2.0 | 同上；源码见 https://github.com/KhronosGroup/MoltenVK |
| SDL2（随引擎分发） | 随引擎 | zlib | 同上 |
| 网易发烧启动器安装包 | 以官方配置接口为准 | 权利人所有，不可再分发 | 由用户通过 `scripts/fetch-launcher.sh` 从网易官方地址下载 |
| 《光·遇》游戏本体 | — | 权利人所有 | 由官方启动器下载，不入仓库 |

**不再分发**：Sikarugir `Creator.app` / `Launcher`（闭源），Apple D3DMetal（限制性许可）。

Wine 以 LGPL-2.1 分发，SkyPort 以动态链接方式使用其可执行文件与库；如你需要 Wine 源码，可按上表地址获取，或运行 `scripts/fetch-engine.sh --with-source`（规划中）。

如有许可证疑问，请先开 issue 再分发。
