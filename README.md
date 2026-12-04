# SkyPort

在 Apple Silicon Mac 上运行**网易发烧（FeverGames）启动器**与**《光·遇》国服**的开源封装。

> 状态：**可运行**。已在 M5 / macOS 27 上验证：启动器可登录、可下载约 5.2 GB 游戏、可进入游戏登录界面。
> 未修改任何游戏或启动器文件；全部兼容性工作都在 Wine 运行时与封装层完成。

## 原理

- 运行时：**Sikarugir Wine 11.0**（CrossOver 风格 wrapper）+ **Mesa KosmicKrisp**（Vulkan→Metal）+ **DXMT / CNC-DDraw**
- 关键环境变量：`SikarugirAppWine11=1`、`CX_ROOT`、`WINEDLLPATH(_DXMT/_CNCD/_PREPEND)`、
  `VK_DRIVER_FILES=…/kosmickrisp_mesa_icd.json`、`WINEESYNC=1`、`MVK_CONFIG_FAST_MATH_ENABLED=0`、`ROSETTA_ADVERTISE_AVX=1`
- 分发：**单文件 App**（`SkyPort.app`，约 2.2 GB，运行时全内置），首次运行把运行时展开到 `~/Games/SkyPort`
- 显示：自动写入 `LogPixels=192` + `RetinaMode=Y`，启动器按 2x 渲染、元素尺寸正常
- 输入法：沿用运行时的 IME 候选框桥接（`Patches/skycn_ime_candidate.dylib`）

## 使用

1. 打开 `SkyPort.app`（首次运行会自动展开运行时，约 2 分钟）
2. 点「启动网易发烧启动器」
3. 在启动器里登录 → 下载《光·遇》→ 开始游戏

游戏与账号数据位置：`~/Games/SkyPort/Wrapper/SkyCN.app/Contents/SharedSupport/prefix`

## 从源码构建

```bash
swiftc -O -o build/app/SkyPort app/main.swift -framework Cocoa
BUNDLE_RUNTIME=0 bash scripts/build-app.sh   # 只构建外壳
BUNDLE_RUNTIME=1 bash scripts/build-app.sh   # 内置运行时（需 ~/Games/SkyPort 已有运行时）
```

## 隐私

- 发行物中**不包含**任何账号、token、设备指纹或用户文件
- prefix 模板只含官方启动器程序与其公开配置，登录/下载都在用户本机完成
- 不收集、不上传任何数据

## 许可

本仓库代码 MIT。内置的 Wine 运行时遵循其各自许可证（Wine LGPL、Mesa、DXMT 等），
详见 `NOTICE.md`。游戏与启动器版权归网易所有，本项目不分发游戏文件。

## 免责声明

仅供个人在自有设备上运行已合法获取的游戏。使用前请阅读 `DISCLAIMER.md`。
