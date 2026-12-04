// SkyPort —— 在 Apple Silicon Mac 上运行网易发烧（FeverGames）启动器与《光·遇》国服
// 极简外壳：只有「启动」「关闭」两个按钮；运行时（Wine + 图形/音频/输入法组件）内置在
// Contents/SharedSupport/Runtime 中，首次运行展开到 ~/Games/SkyPort。
import Cocoa
import AVFoundation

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

func requestMicPermission() {
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { granted in dbg("microphone granted=\(granted)") }
    }
}

struct Runtime {
    let root: String
    let wine: String
    let isSikarugir: Bool
    var wrapperApp: String? = nil
}

func detectRuntime() -> Runtime? {
    let sky = appHome + "/Wrapper/SkyCN.app"
    let skyWine = sky + "/Contents/SharedSupport/wine/bin/wine"
    if exists(skyWine) {
        return Runtime(root: sky + "/Contents/SharedSupport/wine", wine: skyWine,
                       isSikarugir: true, wrapperApp: sky)
    }
    let legacyRoot = envPath("Engine/Wine Staging.app/Contents/Resources/wine")
    if exists(legacyRoot + "/bin/wine") {
        return Runtime(root: legacyRoot, wine: legacyRoot + "/bin/wine", isSikarugir: false)
    }
    return nil
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var launchButton: NSButton!
    var closeButton: NSButton!
    var imeStarted = false
    var imeWatcher: Process?
    var lastFocusMode = -1

    var prefix: String {
        let sky = appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix"
        return exists(sky) ? sky : appHome + "/Wrapper/prefix"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dbg("didFinishLaunching")
        buildMenu()
        requestMicPermission()

        let W: CGFloat = 420, H: CGFloat = 300
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "SkyPort"
        w.center()
        w.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))

        // 图标
        let iconPath = Bundle.main.bundlePath + "/Contents/Resources/AppIcon.icns"
        if let img = NSImage(contentsOfFile: iconPath) {
            let iv = NSImageView(frame: NSRect(x: (W - 104) / 2, y: H - 150, width: 104, height: 104))
            iv.image = img
            iv.imageScaling = .scaleProportionallyUpOrDown
            content.addSubview(iv)
        }

        let title = NSTextField(labelWithString: "光·遇 for Mac")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.alignment = .center
        title.frame = NSRect(x: 20, y: H - 186, width: W - 40, height: 26)
        content.addSubview(title)

        let sub = NSTextField(labelWithString: "网易发烧启动器 · 网易国服")
        sub.font = .systemFont(ofSize: 11)
        sub.textColor = .secondaryLabelColor
        sub.alignment = .center
        sub.frame = NSRect(x: 20, y: H - 208, width: W - 40, height: 18)
        content.addSubview(sub)

        let bw: CGFloat = 150, bh: CGFloat = 44
        launchButton = NSButton(title: "启动", target: self, action: #selector(doLaunch))
        launchButton.bezelStyle = .rounded
        launchButton.keyEquivalent = "\r"
        launchButton.frame = NSRect(x: W / 2 - bw - 12, y: 56, width: bw, height: bh)
        content.addSubview(launchButton)

        closeButton = NSButton(title: "关闭", target: self, action: #selector(doClose))
        closeButton.bezelStyle = .rounded
        closeButton.frame = NSRect(x: W / 2 + 12, y: 56, width: bw, height: bh)
        content.addSubview(closeButton)

        w.contentView = content
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 SkyPort",
                        action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "导出诊断", action: #selector(exportDiagnostics), keyEquivalent: "d")
        appMenu.addItem(withTitle: "打开项目目录", action: #selector(openFolder), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }

    // MARK: - 按钮

    @objc func doLaunch() {
        launchButton.isEnabled = false
        closeButton.isEnabled = true
        bootstrapRuntimeIfNeeded { ok in
            guard ok, let rt = detectRuntime() else {
                dbg("runtime unavailable")
                self.launchButton.isEnabled = true
                return
            }
            self.ensureSupportLibs(rt)
            self.applyDPISettings(rt) {
                self.startLauncherProcess(rt)
                self.startInputMethodWatcher(rt)
            }
        }
    }

    @objc func doClose() {
        // 只关闭 Wine 容器（启动器/游戏进程），App 保持运行
        stopWine()
        launchButton.isEnabled = true
        closeButton.isEnabled = false
        dbg("container stopped")
    }

    func stopWine() {
        guard let rt = detectRuntime() else { return }
        let server = rt.root + "/bin/wineserver"
        var env = runtimeEnvironment(rt)
        env["WINEPREFIX"] = prefix
        for exe in [server, rt.root + "/../bin/wineserver"] {
            guard exists(exe) else { continue }
            let t = Process()
            t.executableURL = URL(fileURLWithPath: exe)
            t.arguments = ["-k"]
            t.environment = env
            try? t.run()
            t.waitUntilExit()
        }
        dbg("wine stopped")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { imeWatcher?.terminate() }

    // MARK: - 内置运行时

    var bundledRuntime: String? {
        let p = Bundle.main.bundlePath + "/Contents/SharedSupport/Runtime"
        return exists(p + "/Diagnostics/wine-build/engine-socketbuf") ? p : nil
    }

    func runtimeStamp() -> String {
        (try? String(contentsOfFile: envPath(".skyport-runtime-version"), encoding: .utf8)) ?? ""
    }

    func bootstrapRuntimeIfNeeded(_ done: @escaping (Bool) -> Void) {
        guard let R = bundledRuntime else { done(true); return }
        let engine = envPath("Diagnostics/wine-build/engine-socketbuf")
        let wrapper = envPath("Wrapper/SkyCN.app")
        let stamp = (try? String(contentsOfFile: R + "/STAMP", encoding: .utf8)) ?? ""
        if exists(engine + "/bin/wine"), exists(wrapper + "/Contents/SharedSupport/wine"),
           runtimeStamp() == stamp, stamp != "" {
            done(true); return
        }
        dbg("bootstrap runtime…")
        DispatchQueue.global().async {
            func copy(_ src: String, _ dst: String) {
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                t.arguments = [src, dst]
                try? t.run(); t.waitUntilExit()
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
            let p = wrapper + "/Contents/SharedSupport/prefix"
            if !exists(p) {
                try? FileManager.default.createDirectory(
                    atPath: wrapper + "/Contents/SharedSupport", withIntermediateDirectories: true)
                copy(R + "/prefix-template", p)
            }
            let users = p + "/drive_c/users"
            let me = NSUserName()
            if !exists(users + "/" + me), exists(users + "/Sikarugir") {
                try? FileManager.default.createSymbolicLink(atPath: users + "/" + me,
                                                            withDestinationPath: "Sikarugir")
            }
            if !exists(p + "/dosdevices/z:") {
                try? FileManager.default.createSymbolicLink(atPath: p + "/dosdevices/z:",
                                                            withDestinationPath: "/")
            }
            try? stamp.write(toFile: envPath(".skyport-runtime-version"), atomically: true, encoding: .utf8)
            DispatchQueue.main.async { done(true) }
        }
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
        e["LANG"] = "zh_CN.UTF-8"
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

    func applyDPISettings(_ rt: Runtime, completion: @escaping () -> Void) {
        let marker = prefix + "/.skyport-dpi-applied"
        if exists(marker) { completion(); return }
        let regPath = prefix + "/user.reg"
        guard var text = try? String(contentsOfFile: regPath, encoding: .utf8) else { completion(); return }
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
        completion()
    }

    // MARK: - 启动器

    func startLauncherProcess(_ rt: Runtime) {
        let logDir = appHome + "/Logs"
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        let logPath = logDir + "/skyport-launcher.log"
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
            dbg("launcher pid=\(task.processIdentifier)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                if let b = self.launchButton { b.isEnabled = true }
            }
        } catch {
            dbg("launcher start failed: \(error.localizedDescription)")
            launchButton.isEnabled = true
        }
    }

    // MARK: - 输入法自动切换（常驻轻量查询进程）

    func startInputMethodWatcher(_ rt: Runtime) {
        if imeStarted { return }
        imeStarted = true
        let ctlSrc = Bundle.main.bundlePath + "/Contents/Resources/skyport-ctl.exe"
        let ctlDst = prefix + "/drive_c/skyport-ctl.exe"
        if exists(ctlSrc) {
            try? FileManager.default.removeItem(atPath: ctlDst)
            try? FileManager.default.copyItem(atPath: ctlSrc, toPath: ctlDst)
        }
        guard exists(ctlDst) else { dbg("IME: ctl missing"); return }
        let w = Process()
        w.executableURL = URL(fileURLWithPath: rt.wine)
        w.arguments = ["C:\\skyport-ctl.exe", "watchfocus", "C:\\skyport-focus.txt", "250"]
        w.environment = runtimeEnvironment(rt)
        w.standardOutput = FileHandle.nullDevice
        w.standardError = FileHandle.nullDevice
        do { try w.run(); imeWatcher = w } catch { dbg("IME: watcher failed"); return }
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.readFocusState()
        }
        dbg("IME: watcher started")
    }

    func readFocusState() {
        let path = prefix + "/drive_c/skyport-focus.txt"
        guard let txt = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let parts = txt.split(separator: " ")
        guard let first = parts.first, let mode = Int(first), mode != lastFocusMode else { return }
        lastFocusMode = mode
        switchInputSource(chinese: mode >= 2)
        dbg("IME: mode=\(mode) chat=\(mode >= 2)")
    }

    func switchInputSource(chinese: Bool) {
        let tool = Bundle.main.bundlePath + "/Contents/Resources/imeswitch"
        guard exists(tool) else { return }
        let t = Process()
        t.executableURL = URL(fileURLWithPath: tool)
        t.arguments = [chinese ? "com.apple.inputmethod.SCIM.ITABC" : "com.apple.keylayout.ABC"]
        try? t.run()
        t.waitUntilExit()
    }

    // MARK: - 菜单动作

    @objc func exportDiagnostics() {
        let script = Bundle.main.bundlePath + "/Contents/Resources/diagnose.sh"
        guard exists(script) else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [script]
        var env = ProcessInfo.processInfo.environment
        env["SKYPORT_HOME"] = appHome
        task.environment = env
        try? task.run()
        task.waitUntilExit()
        NSWorkspace.shared.open(URL(fileURLWithPath: appHome + "/Diagnostics"))
    }

    @objc func showAbout() {
        let alert = NSAlert()
        alert.messageText = "SkyPort"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        alert.informativeText = """
        版本 \(version)

        在 Apple Silicon Mac 上运行网易发烧（FeverGames）启动器与《光·遇》国服的兼容层封装。

        GitHub：
        https://github.com/flowerat2074-coder/skycn-port

        声明：
        · 非官方项目，与网易、thatgamecompany 无任何关联
        · 不修改游戏或启动器文件，不分发游戏内容
        · 不收集、不上传任何账号或使用数据
        · 仅供在自有设备上运行已合法获取的游戏
        · 内置运行时遵循其各自开源许可证，详见仓库 NOTICE.md
        """
        alert.addButton(withTitle: "打开 GitHub")
        alert.addButton(withTitle: "好")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://github.com/flowerat2074-coder/skycn-port")!)
        }
    }

    @objc func openFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: appHome))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
