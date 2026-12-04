// SkyPort —— 在 Apple Silicon Mac 上启动网易发烧（FeverGames）与《光·遇》国服
//
// 分发方式：单文件 App。运行时（Sikarugir Wine 11.0 + Mesa KosmicKrisp + DXMT +
// wrapper + prefix 模板）内置在 App 的 Contents/SharedSupport/Runtime 中，
// 首次运行自动展开到 ~/Games/SkyPort，之后直接启动网易启动器。
import Cocoa
import AVFoundation
import ApplicationServices

let appHome = ProcessInfo.processInfo.environment["SKYPORT_HOME"]
    ?? (NSHomeDirectory() + "/Games/SkyPort")

func envPath(_ rel: String) -> String { appHome + "/" + rel }
func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }

func dbg(_ m: String) {
    let dir = NSHomeDirectory() + "/Games/SkyPort/Logs"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let f = dir + "/app-startup.log"
    let line = m + "\n"
    if let h = FileHandle(forWritingAtPath: f) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
    } else {
        try? line.write(toFile: f, atomically: true, encoding: .utf8)
    }
}

// MARK: - 输入相关（麦克风授权）

func requestMicPermission() {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            dbg("microphone granted=\(granted)")
        }
    default:
        break
    }
}

struct Runtime {
    let root: String        // Sikarugir: SharedSupport/wine；Gcenx: Engine/.../wine
    let wine: String
    let isSikarugir: Bool
    var wrapperApp: String? = nil   // 若为 SkyCN 布局，指向 .app 根
}

func detectRuntime() -> Runtime? {
    // 优先：与 SkyCN 安装后完全一致的 wrapper 布局
    let sky = appHome + "/Wrapper/SkyCN.app"
    let skyWine = sky + "/Contents/SharedSupport/wine/bin/wine"
    if exists(skyWine) {
        return Runtime(root: sky + "/Contents/SharedSupport/wine", wine: skyWine,
                       isSikarugir: true, wrapperApp: sky)
    }
    let sik = envPath("Runtime")
    if exists(sik + "/wine/bin/wine") {
        return Runtime(root: sik, wine: sik + "/wine/bin/wine", isSikarugir: true)
    }
    let legacyRoot = envPath("Engine/Wine Staging.app/Contents/Resources/wine")
    if exists(legacyRoot + "/bin/wine") {
        return Runtime(root: legacyRoot, wine: legacyRoot + "/bin/wine", isSikarugir: false)
    }
    return nil
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var statusLabels: [String: NSTextField] = [:]
    var logView: NSTextView!
    var launchButton: NSButton!
    var imeStarted = false

    var prefix: String {
        let sky = appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix"
        return exists(sky) ? sky : appHome + "/Wrapper/prefix"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dbg("didFinishLaunching " + ISO8601DateFormatter().string(from: Date()))
        buildMenu()

        let W: CGFloat = 640, H: CGFloat = 580
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "光·遇 for Mac"
        w.center()
        let content = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))

        let title = NSTextField(labelWithString: "SkyPort")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.frame = NSRect(x: 20, y: H - 52, width: 400, height: 30)
        content.addSubview(title)

        let subtitle = NSTextField(labelWithString: "网易发烧启动器与《光·遇》国服的兼容环境")
        subtitle.textColor = .secondaryLabelColor
        subtitle.frame = NSRect(x: 20, y: H - 74, width: 500, height: 18)
        content.addSubview(subtitle)

        let keys = ["运行时", "Wine 引擎", "独立前缀", "网易启动器", "游戏文件", "输入法桥接"]
        var y = H - 104
        for key in keys {
            let name = NSTextField(labelWithString: key)
            name.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
            name.frame = NSRect(x: 22, y: y, width: 92, height: 18)
            content.addSubview(name)
            let value = NSTextField(labelWithString: "检查中…")
            value.textColor = .secondaryLabelColor
            value.lineBreakMode = .byTruncatingMiddle
            value.frame = NSRect(x: 120, y: y, width: 480, height: 18)
            content.addSubview(value)
            statusLabels[key] = value
            y -= 24
        }

        y -= 10
        launchButton = NSButton(title: "启动网易发烧启动器", target: self, action: #selector(launchLauncher))
        launchButton.bezelStyle = .rounded
        launchButton.keyEquivalent = "\r"
        launchButton.frame = NSRect(x: 20, y: y, width: 190, height: 30)
        content.addSubview(launchButton)

        let diag = NSButton(title: "导出诊断", target: self, action: #selector(exportDiagnostics))
        diag.bezelStyle = .rounded
        diag.frame = NSRect(x: 220, y: y, width: 110, height: 30)
        content.addSubview(diag)

        let micTest = NSButton(title: "麦克风自检", target: self, action: #selector(micSelfTest))
        micTest.bezelStyle = .rounded
        micTest.frame = NSRect(x: 340, y: y, width: 130, height: 30)
        content.addSubview(micTest)

        let folder = NSButton(title: "打开项目目录", target: self, action: #selector(openFolder))
        folder.bezelStyle = .rounded
        folder.frame = NSRect(x: 480, y: y, width: 130, height: 30)
        content.addSubview(folder)

        y -= 36
        let note = NSTextField(labelWithString: "首次使用：在启动器里登录并下载游戏（约 5.2 GB）。")
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.frame = NSRect(x: 22, y: y, width: 590, height: 16)
        content.addSubview(note)

        y -= 14
        let scroll = NSScrollView(frame: NSRect(x: 20, y: 16, width: W - 40, height: y - 16))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: scroll.bounds)
        tv.isEditable = false
        tv.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        tv.string = "就绪。\n"
        scroll.documentView = tv
        content.addSubview(scroll)
        logView = tv

        w.contentView = content
        w.makeKeyAndOrderFront(nil)
        requestMicPermission()
        window = w
        refreshStatus()

        if CommandLine.arguments.contains("--diag") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.exportDiagnostics() }
        }
        if CommandLine.arguments.contains("--mictest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.micSelfTest() }
        }
        if CommandLine.arguments.contains("--launch") {
            log("检测到 --launch，自动启动…")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.launchLauncher() }
        }
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 SkyPort",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }

    func log(_ s: String) {
        DispatchQueue.main.async {
            self.logView.string += s + "\n"
            self.logView.scrollToEndOfDocument(nil)
        }
    }

    func refreshStatus() {
        let rt = detectRuntime()
        set("运行时", rt == nil ? "缺失" : (rt!.isSikarugir ? "Sikarugir 11.0" : "Gcenx 11.x"))
        set("Wine 引擎", rt == nil ? "缺失" : "就绪")
        set("独立前缀", exists(prefix) ? "就绪" : "缺失")
        set("网易启动器", exists(prefix + "/drive_c/Program Files/FeverGames/FeverGamesLauncher.exe")
            ? "已安装" : "未安装")
        set("游戏文件", exists(prefix + "/drive_c/FeverApps/sky/Sky.exe") ? "已下载（5.2 GB）" : "未下载")
        let ime = appHome + "/Patches/skycn_ime_candidate.dylib"
        set("输入法桥接", exists(ime) ? "已启用" : "未安装")
    }

    func set(_ key: String, _ text: String) {
        DispatchQueue.main.async { self.statusLabels[key]?.stringValue = text }
    }

    // MARK: - 内置运行时（单 App 分发）

    var bundledRuntime: String? {
        let p = Bundle.main.bundlePath + "/Contents/SharedSupport/Runtime"
        return exists(p + "/Diagnostics/wine-build/engine-socketbuf") ? p : nil
    }

    func runtimeStamp() -> String {
        (try? String(contentsOfFile: envPath(".skyport-runtime-version"), encoding: .utf8)) ?? ""
    }

    /// 首次运行/运行时版本变化时，把 App 内置运行时展开到用户目录
    func bootstrapRuntimeIfNeeded(_ done: @escaping (Bool) -> Void) {
        guard let R = bundledRuntime else { done(true); return }
        let engine = envPath("Diagnostics/wine-build/engine-socketbuf")
        let wrapper = envPath("Wrapper/SkyCN.app")
        let stamp = (try? String(contentsOfFile: R + "/STAMP", encoding: .utf8)) ?? ""
        if exists(engine + "/bin/wine"), exists(wrapper + "/Contents/SharedSupport/wine"),
           runtimeStamp() == stamp, stamp != "" {
            done(true); return
        }
        log("首次运行：正在展开内置运行时（约 2 GB，只需一次）…")
        DispatchQueue.global().async {
            func copy(_ src: String, _ dst: String) {
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                t.arguments = [src, dst]
                try? t.run()
                t.waitUntilExit()
            }
            try? FileManager.default.createDirectory(atPath: engine, withIntermediateDirectories: true)
            copy(R + "/Diagnostics/wine-build/engine-socketbuf", engine)
            if exists(R + "/Diagnostics/gpu-spoof") {
                copy(R + "/Diagnostics/gpu-spoof", envPath("Diagnostics/gpu-spoof"))
            }
            try? FileManager.default.createDirectory(atPath: wrapper, withIntermediateDirectories: true)
            copy(R + "/Wrapper/SkyCN.app", wrapper)
            try? FileManager.default.createDirectory(atPath: envPath("Patches"), withIntermediateDirectories: true)
            copy(R + "/Patches", envPath("Patches"))
            let prefix = wrapper + "/Contents/SharedSupport/prefix"
            if !exists(prefix) {
                try? FileManager.default.createDirectory(
                    atPath: wrapper + "/Contents/SharedSupport", withIntermediateDirectories: true)
                copy(R + "/prefix-template", prefix)
            }
            // Wine 用户目录映射：当前用户 -> 模板里的 Sikarugir
            let users = prefix + "/drive_c/users"
            let me = NSUserName()
            if !exists(users + "/" + me), exists(users + "/Sikarugir") {
                try? FileManager.default.createSymbolicLink(atPath: users + "/" + me,
                                                            withDestinationPath: "Sikarugir")
            }
            if !exists(prefix + "/dosdevices/z:") {
                try? FileManager.default.createSymbolicLink(atPath: prefix + "/dosdevices/z:",
                                                            withDestinationPath: "/")
            }
            try? stamp.write(toFile: envPath(".skyport-runtime-version"), atomically: true, encoding: .utf8)
            DispatchQueue.main.async {
                self.log("运行时已就绪。")
                done(true)
            }
        }
    }

    // MARK: - 输入法自动切换（常驻轻量查询进程，避免反复唤醒 Wine）

    var imeWatcher: Process?

    func startInputMethodWatcher(_ rt: Runtime) {
        if imeStarted { return }
        imeStarted = true
        // 把控制工具放进 prefix，启动常驻的焦点查询进程
        let ctlSrc = Bundle.main.bundlePath + "/Contents/Resources/skyport-ctl.exe"
        let ctlDst = prefix + "/drive_c/skyport-ctl.exe"
        if exists(ctlSrc) {
            try? FileManager.default.removeItem(atPath: ctlDst)
            try? FileManager.default.copyItem(atPath: ctlSrc, toPath: ctlDst)
        }
        guard exists(ctlDst) else { dbg("IME: 缺少 skyport-ctl.exe"); return }
        let w = Process()
        w.executableURL = URL(fileURLWithPath: rt.wine)
        w.arguments = ["C:\\skyport-ctl.exe", "watchfocus", "C:\\skyport-focus.txt", "250"]
        w.environment = runtimeEnvironment(rt)
        w.standardOutput = FileHandle.nullDevice
        w.standardError = FileHandle.nullDevice
        do { try w.run(); imeWatcher = w } catch { dbg("IME: 焦点查询进程启动失败") ; return }
        dbg("IME: watchfocus started pid=\(w.processIdentifier)")
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.readFocusState()
        }
        log("输入法焦点监听已启动（聊天框自动中英切换）")
    }

    var lastFocusMode = -1

    func readFocusState() {
        let path = prefix + "/drive_c/skyport-focus.txt"
        guard let txt = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let parts = txt.split(separator: " ")
        guard let first = parts.first, let mode = Int(first) else { return }
        guard mode != lastFocusMode else { return }
        lastFocusMode = mode
        let chat = (mode >= 2)
        switchInputSource(chinese: chat)
        dbg("IME: mode=\(mode) chat=\(chat)")
        log(chat ? "聊天框已聚焦 → 切换到中文" : "离开聊天框 → 切换到英文")
    }

    func switchInputSource(chinese: Bool) {
        let tool = Bundle.main.bundlePath + "/Contents/Resources/imeswitch"
        guard exists(tool) else { dbg("IME: imeswitch 缺失"); return }
        let t = Process()
        t.executableURL = URL(fileURLWithPath: tool)
        t.arguments = [chinese ? "com.apple.inputmethod.SCIM.ITABC" : "com.apple.keylayout.ABC"]
        try? t.run()
        t.waitUntilExit()
    }

    // MARK: - 运行时环境

    func ensureSupportLibs(_ rt: Runtime) {
        let tmp = "/tmp/libinotify.0.dylib"
        guard rt.isSikarugir, !exists(tmp) else { return }
        let base = rt.wrapperApp.map { $0 + "/Contents/Frameworks" } ?? (rt.root + "/Frameworks")
        let src = base + "/libinotify.0.dylib"
        if exists(src) { try? FileManager.default.copyItem(atPath: src, toPath: tmp) }
    }

    func runtimeEnvironment(_ rt: Runtime) -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["WINEPREFIX"] = prefix
        e["ROSETTA_ADVERTISE_AVX"] = "1"
        e["LANG"] = "C.UTF-8"
        guard rt.isSikarugir else {
            e["WINEDEBUG"] = "-all"
            return e
        }
        let fw = rt.wrapperApp.map { $0 + "/Contents/Frameworks" } ?? (rt.root + "/Frameworks")
        let res = rt.wrapperApp.map { $0 + "/Contents/Resources" } ?? (rt.root + "/Resources")
        let libs = rt.root + "/lib/"
        e["CX_ROOT"] = rt.root
        e["WINEDLLPATH"] = [libs + "x86_64-windows", libs + "i386-windows", libs + "x86_64-unix"]
            .joined(separator: ":")
        e["WINEDLLPATH_CNCD"] = fw + "/renderer/cnc_ddraw/wine"
        e["WINEDLLPATH_DXMT"] = fw + "/renderer/dxmt/wine"
        e["WINEDLLPATH_PREPEND"] = fw + "/renderer/dxmt/wine"
        e["VK_DRIVER_FILES"] = res + "/vulkan/icd.d/kosmickrisp_mesa_icd.json"
        e["GST_PLUGIN_PATH"] = fw + "/GStreamer.framework/Libraries/gstreamer-1.0"
        let gptk = fw + "/renderer/d3dmetal/external/libd3dshared.dylib"
        e["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = gptk
        e["CX_APPLEGPT_LIBD3DSHARED_PATH"] = gptk
        e["SikarugirAppWine11"] = "1"
        e["WINEESYNC"] = "1"
        e["WINEMSYNC"] = "0"
        e["CX_FWD_COMPAT_GL_CTX"] = "1"
        e["DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN"] = "1"
        e["MVK_CONFIG_FAST_MATH_ENABLED"] = "0"
        e["MVK_CONFIG_RESUME_LOST_DEVICE"] = "1"
        e["MTL_HUD_ENABLED"] = "0"
        e["QMLSCENE_DEVICE"] = "softwarecontext"
        e["SDL_JOYSTICK_MFI"] = "0"
        e["WINEBOOT_HIDE_DIALOG"] = "1"
        e["WINEDEBUG"] = "err-all,warn-all,fixme-all,trace-all"
        e["PATH"] = rt.root + "/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return e
    }

    /// 直接改写 prefix 的 user.reg 写入 DPI 设置（比 wine reg 快且离线可用）
    func applyDPISettings(_ rt: Runtime, completion: @escaping () -> Void) {
        let marker = prefix + "/.skyport-dpi-applied"
        if exists(marker) { completion(); return }
        let regPath = prefix + "/user.reg"
        guard var text = try? String(contentsOfFile: regPath, encoding: .utf8) else {
            completion(); return
        }
        func ensure(_ section: String, _ key: String, _ value: String) {
            let header = "[" + section + "]"
            if let range = text.range(of: header) {
                let blockStart = range.upperBound
                var blockEnd = text.endIndex
                if let next = text.range(of: "\n[", range: blockStart..<text.endIndex) {
                    blockEnd = next.lowerBound
                }
                let block = text[blockStart..<blockEnd]
                if !String(block).contains("\"" + key + "\"") {
                    text = text.replacingCharacters(in: blockStart..<blockStart,
                                                    with: "\n\"" + key + "\"=" + value)
                }
            } else {
                text += "\n[" + section + "] 1790000000\n\"" + key + "\"=" + value + "\n"
            }
        }
        ensure("Control Panel\\\\Desktop", "LogPixels", "dword:000000c0")
        ensure("Software\\\\Wine\\\\Mac Driver", "RetinaMode", "\"y\"")
        try? text.write(toFile: regPath, atomically: true, encoding: .utf8)
        FileManager.default.createFile(atPath: marker, contents: Data())
        log("已写入 DPI 设置（192 DPI / Retina）。")
        completion()
    }

    // MARK: - 动作

    @objc func launchLauncher() {
        launchButton.isEnabled = false
        bootstrapRuntimeIfNeeded { ok in
            guard ok, let rt = detectRuntime() else {
                self.log("运行时不可用")
                self.launchButton.isEnabled = true
                return
            }
            self.ensureSupportLibs(rt)
            self.applyDPISettings(rt) { self.startLauncher(rt) }
        }
    }

    func startLauncher(_ rt: Runtime) {
        let logPath = appHome + "/Logs/skyport-launcher.log"
        try? FileManager.default.createDirectory(atPath: appHome + "/Logs",
                                                 withIntermediateDirectories: true)
        log("启动网易发烧启动器…")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: rt.wine)
        task.arguments = ["FeverGamesLauncher.exe"]
        task.currentDirectoryURL = URL(fileURLWithPath: prefix + "/drive_c/Program Files/FeverGames")
        task.environment = runtimeEnvironment(rt)
        FileManager.default.createFile(atPath: logPath, contents: nil)
        if let fh = FileHandle(forWritingAtPath: logPath) {
            task.standardOutput = fh
            task.standardError = fh
        }
        do {
            try task.run()
            log("已启动（PID \(task.processIdentifier)）。窗口出现需要几秒。")
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.injectHooks(rt) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.startInputMethodWatcher(rt) }
        } catch {
            log("启动失败：\(error.localizedDescription)")
            launchButton.isEnabled = true
        }
    }

    func injectHooks(_ rt: Runtime) {
        // SkyCN 布局的引擎脚本已内置 loopback 修复，无需再注入
        guard rt.isSikarugir, rt.wrapperApp == nil else {
            launchButton.isEnabled = true
            return
        }
        let ctl = Bundle.main.bundlePath + "/Contents/Resources/skyport-ctl.exe"
        guard exists(ctl) else { return }
        let dst = prefix + "/drive_c/windows/system32/skyport_hooks.dll"
        if let src = Bundle.main.bundlePath + "/Contents/Resources/skyport_hooks.dll" as String?,
           exists(src) {
            try? FileManager.default.removeItem(atPath: dst)
            try? FileManager.default.copyItem(atPath: src, toPath: dst)
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: rt.wine)
        task.arguments = [ctl, "watchinject",
                          "C:\\windows\\system32\\skyport_hooks.dll",
                          "FeverGamesInstaller", "30"]
        task.environment = runtimeEnvironment(rt)
        do {
            try task.run()
            log("已注入兼容钩子。")
        } catch {
            log("钩子注入失败：\(error.localizedDescription)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.launchButton.isEnabled = true }
    }

    @objc func exportDiagnostics() {
        let script = Bundle.main.bundlePath + "/Contents/Resources/diagnose.sh"
        guard exists(script) else { log("缺少诊断脚本"); return }
        log("正在生成诊断包…")
        DispatchQueue.global().async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/bash")
            task.arguments = [script]
            var env = ProcessInfo.processInfo.environment
            env["SKYPORT_HOME"] = appHome
            task.environment = env
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            do { try task.run() } catch {
                DispatchQueue.main.async { self.log("诊断失败：\(error.localizedDescription)") }
                return
            }
            task.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async {
                for line in out.split(separator: "\n").suffix(4) { self.log(String(line)) }
                NSWorkspace.shared.open(URL(fileURLWithPath: appHome + "/Diagnostics"))
            }
        }
    }

    func runProbe(_ name: String, _ outName: String, rt: Runtime) {
        let probe = Bundle.main.bundlePath + "/Contents/Resources/" + name
        guard exists(probe) else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: rt.wine)
        task.arguments = [probe]
        task.environment = self.runtimeEnvironment(rt)
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return }
        task.waitUntilExit()
        let path = self.prefix + "/drive_c/" + outName
        if let txt = try? String(contentsOfFile: path, encoding: .utf8) {
            for line in txt.split(separator: "\n") {
                DispatchQueue.main.async { self.log(String(line)); dbg("probe: " + String(line)) }
            }
        }
    }

    @objc func micSelfTest() {
        guard let rt = detectRuntime() else { log("找不到运行时"); return }
        log("正在检测 Wine 麦克风采集…")
        DispatchQueue.global().async {
            self.runProbe("micprobe.exe", "micprobe-out.txt", rt: rt)
            self.runProbe("wasapiprobe.exe", "wasapi-out.txt", rt: rt)
            DispatchQueue.main.async { self.log("探针结束") }
        }
    }

    @objc func micSelfTestOld() {
        guard let rt = detectRuntime() else { log("找不到运行时"); return }
        let probe = Bundle.main.bundlePath + "/Contents/Resources/micprobe.exe"
        guard exists(probe) else { log("缺少麦克风探针"); return }
        log("正在检测 Wine 麦克风采集…")
        DispatchQueue.global().async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: rt.wine)
            task.arguments = [probe]
            task.environment = self.runtimeEnvironment(rt)
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            do { try task.run() } catch {
                DispatchQueue.main.async { self.log("探针启动失败：\(error.localizedDescription)") }
                return
            }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            task.waitUntilExit()
            var result = out
            let resultPath = self.prefix + "/drive_c/micprobe-out.txt"
            if let txt = try? String(contentsOfFile: resultPath, encoding: .utf8), !txt.isEmpty {
                result = txt
            }
            DispatchQueue.main.async {
                for line in result.split(separator: "\n") {
                    self.log(String(line)); dbg("micprobe: " + String(line))
                }
                self.log("探针结束（exit \(task.terminationStatus)）")
                dbg("micprobe exit=\(task.terminationStatus)")
            }
        }
    }

    @objc func openFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: appHome))
    }

    func applicationWillTerminate(_ notification: Notification) {
        imeWatcher?.terminate()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
