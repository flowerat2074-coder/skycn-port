// SkyPort —— 网易发烧启动器 / 《光·遇》国服 兼容层（容器管理器版）
//
// 设计目标：多容器（多开）、每个容器独立 Wine prefix；
// 左侧缩略图（占位绘制）、可自定义名称、右侧「打开 / 关闭（杀进程）/ 设置」。
import Cocoa
import AVFoundation

let appHome = ProcessInfo.processInfo.environment["SKYPORT_HOME"]
    ?? (NSHomeDirectory() + "/Games/SkyPort")

let containersRoot = NSHomeDirectory() + "/Documents/SkyPort"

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

// MARK: - 运行时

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

func bundledRuntime() -> String? {
    let p = Bundle.main.bundlePath + "/Contents/SharedSupport/Runtime"
    return exists(p + "/Diagnostics/wine-build/engine-socketbuf") ? p : nil
}

func runtimeEnvironment(_ rt: Runtime, winPrefix: String) -> [String: String] {
    var e = ProcessInfo.processInfo.environment
    e["WINEPREFIX"] = winPrefix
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

// MARK: - 容器

struct Container: Codable {
    var id: String
    var name: String
    var prefix: String
    var createdAt: Double
}

final class ContainerStore {
    static let shared = ContainerStore()
    var items: [Container] = []
    private let path = envPath("containers.json")

    init() { load() }

    /// 旧版本是「单 prefix」模型：把已有 prefix 迁移成容器记录，不移动数据
    private func legacyPrefixes() -> [String] {
        [
            appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix",
            appHome + "/Wrapper/prefix",
        ]
    }

    private func orphanPrefixes() -> [String] {
        var out: [String] = []
        let dir = appHome + "/Containers"
        if let subs = try? FileManager.default.contentsOfDirectory(atPath: dir) {
            for d in subs {
                let p = dir + "/" + d + "/prefix"
                if exists(p) { out.append(p) }
            }
        }
        return out
    }

    private func load() {
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let list = try? JSONDecoder().decode([Container].self, from: data), !list.isEmpty {
            items = list
            adoptOrphans()
            migrateToDocuments()
            return
        }

        var migrated: [Container] = []
        var index = 0
        for p in legacyPrefixes() where exists(p) {
            let c = Container(id: index == 0 ? "default" : UUID().uuidString,
                              name: "容器 #\(index)",
                              prefix: p,
                              createdAt: Date().timeIntervalSince1970)
            migrated.append(c)
            index += 1
            dbg("migrate legacy prefix -> container: \(p)")
        }
        if migrated.isEmpty {
            migrated = [Container(id: "default", name: "容器 #0",
                                  prefix: appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix",
                                  createdAt: Date().timeIntervalSince1970)]
        }
        items = migrated
        adoptOrphans()
        migrateToDocuments()
        save()
        dbg("containers migrated: \(items.count)")
    }

    /// 把容器统一迁移到 ~/Documents/SkyPort/<id>/prefix
    private func migrateToDocuments() {
        try? FileManager.default.createDirectory(atPath: containersRoot, withIntermediateDirectories: true)
        var changed = false
        for i in items.indices {
            let c = items[i]
            if c.prefix.hasPrefix(containersRoot + "/") { continue }
            guard exists(c.prefix) else { continue }
            let targetDir = containersRoot + "/" + c.id
            let targetPrefix = targetDir + "/prefix"
            if exists(targetPrefix) { continue }
            try? FileManager.default.createDirectory(atPath: targetDir, withIntermediateDirectories: true)
            var moved = false
            do {
                try FileManager.default.moveItem(atPath: c.prefix, toPath: targetPrefix)
                moved = true
            } catch {
                // 跨卷回退：复制后删除
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                t.arguments = [c.prefix, targetPrefix]
                try? t.run(); t.waitUntilExit()
                if exists(targetPrefix) {
                    try? FileManager.default.removeItem(atPath: c.prefix)
                    moved = true
                }
            }
            if moved {
                items[i].prefix = targetPrefix
                changed = true
                dbg("migrate container \(c.name) -> \(targetPrefix)")
            }
        }
        if changed { save() }
    }

    private func adoptOrphans() {
        let known = Set(items.map { $0.prefix })
        for p in orphanPrefixes() where !known.contains(p) {
            items.append(Container(id: UUID().uuidString,
                                   name: "容器 #\(items.count)",
                                   prefix: p,
                                   createdAt: Date().timeIntervalSince1970))
            dbg("adopt existing container prefix: \(p)")
        }
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    func add(name: String, prefix: String) -> Container {
        let c = Container(id: UUID().uuidString,
                          name: name,
                          prefix: prefix,
                          createdAt: Date().timeIntervalSince1970)
        items.append(c)
        save()
        return c
    }

    func update(_ c: Container) {
        if let i = items.firstIndex(where: { $0.id == c.id }) { items[i] = c; save() }
    }
}

// MARK: - 占位缩略图

func placeholderThumbnail(index: Int, size: NSSize) -> NSImage {
    let palettes: [(NSColor, NSColor)] = [
        (NSColor(calibratedRed: 0.36, green: 0.62, blue: 0.95, alpha: 1),
         NSColor(calibratedRed: 0.93, green: 0.63, blue: 0.86, alpha: 1)),
        (NSColor(calibratedRed: 0.18, green: 0.42, blue: 0.68, alpha: 1),
         NSColor(calibratedRed: 0.55, green: 0.86, blue: 0.94, alpha: 1)),
        (NSColor(calibratedRed: 0.45, green: 0.32, blue: 0.78, alpha: 1),
         NSColor(calibratedRed: 0.96, green: 0.55, blue: 0.42, alpha: 1)),
        (NSColor(calibratedRed: 0.15, green: 0.55, blue: 0.48, alpha: 1),
         NSColor(calibratedRed: 0.93, green: 0.86, blue: 0.45, alpha: 1)),
    ]
    let p = palettes[index % palettes.count]
    let img = NSImage(size: size)
    img.lockFocus()
    let rect = NSRect(origin: .zero, size: size)
    let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
    let grad = NSGradient(starting: p.0, ending: p.1)
    grad?.draw(in: path, angle: -50)
    // 云层占位
    let cloud = NSBezierPath(ovalIn: NSRect(x: size.width * 0.12, y: size.height * 0.48,
                                            width: size.width * 0.42, height: size.height * 0.3))
    NSColor(white: 1, alpha: 0.35).setFill(); cloud.fill()
    let cloud2 = NSBezierPath(ovalIn: NSRect(x: size.width * 0.42, y: size.height * 0.55,
                                             width: size.width * 0.46, height: size.height * 0.34))
    NSColor(white: 1, alpha: 0.22).setFill(); cloud2.fill()
    let word = "光·遇" as NSString
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: max(13, size.height * 0.2), weight: .bold),
        .foregroundColor: NSColor(white: 1, alpha: 0.92)
    ]
    let ws = word.size(withAttributes: attrs)
    word.draw(at: NSPoint(x: 10, y: size.height - ws.height - 8), withAttributes: attrs)
    img.unlockFocus()
    return img
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - 容器行视图

final class ContainerRowView: NSView {
    let container: Container
    let index: Int
    var onLaunch: ((Container) -> Void)?
    var onKill: ((Container) -> Void)?
    var onSettings: ((Container) -> Void)?
    var onDelete: ((Container) -> Void)?

    private let nameLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let thumb = NSImageView()
    private let launchButton = NSButton()
    private let killButton = NSButton()
    private let settingsButton = NSButton()
    private let deleteButton = NSButton()

    init(container: Container, index: Int, width: CGFloat) {
        self.container = container
        self.index = index
        let h: CGFloat = 88
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        wantsLayer = true
        layer?.cornerRadius = 10

        thumb.image = placeholderThumbnail(index: index, size: NSSize(width: 96, height: 54))
        thumb.frame = NSRect(x: 10, y: 17, width: 96, height: 54)
        thumb.imageScaling = .scaleAxesIndependently
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 8
        thumb.layer?.masksToBounds = true
        addSubview(thumb)

        nameLabel.stringValue = container.name
        nameLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: 118, y: h - 32, width: width - 360, height: 20)
        addSubview(nameLabel)

        metaLabel.stringValue = "Sikarugir 11.0 · 独立前缀"
        metaLabel.font = .systemFont(ofSize: 10)
        metaLabel.textColor = NSColor(calibratedWhite: 0.62, alpha: 1)
        metaLabel.frame = NSRect(x: 118, y: h - 50, width: width - 360, height: 14)
        addSubview(metaLabel)

        statusLabel.stringValue = "未运行"
        statusLabel.font = .systemFont(ofSize: 10, weight: .medium)
        statusLabel.textColor = NSColor(calibratedWhite: 0.7, alpha: 1)
        statusLabel.frame = NSRect(x: 118, y: 16, width: 120, height: 14)
        addSubview(statusLabel)

        // 右侧按钮：打开 / 关闭 / 设置 / 删除
        let btnW: CGFloat = 50, btnH: CGFloat = 26, gap: CGFloat = 6
        var bx = width - 10 - btnW
        deleteButton.title = "删除"
        deleteButton.bezelStyle = .rounded
        deleteButton.font = .systemFont(ofSize: 11)
        deleteButton.target = self
        deleteButton.action = #selector(deleteTapped)
        deleteButton.frame = NSRect(x: bx, y: (h - btnH) / 2, width: btnW, height: btnH)
        addSubview(deleteButton)

        bx -= btnW + gap
        settingsButton.title = "设置"
        settingsButton.bezelStyle = .rounded
        settingsButton.font = .systemFont(ofSize: 11)
        settingsButton.target = self
        settingsButton.action = #selector(settingsTapped)
        settingsButton.frame = NSRect(x: bx, y: (h - btnH) / 2, width: btnW, height: btnH)
        addSubview(settingsButton)

        bx -= btnW + gap
        killButton.title = "关闭"
        killButton.bezelStyle = .rounded
        killButton.font = .systemFont(ofSize: 11)
        killButton.target = self
        killButton.action = #selector(killTapped)
        killButton.frame = NSRect(x: bx, y: (h - btnH) / 2, width: btnW, height: btnH)
        addSubview(killButton)

        bx -= btnW + gap
        launchButton.title = "打开"
        launchButton.bezelStyle = .rounded
        launchButton.font = .systemFont(ofSize: 11)
        launchButton.target = self
        launchButton.action = #selector(launchTapped)
        launchButton.frame = NSRect(x: bx, y: (h - btnH) / 2, width: btnW, height: btnH)
        addSubview(launchButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }

    func setRunning(_ running: Bool) {
        statusLabel.stringValue = running ? "运行中" : "未运行"
        statusLabel.textColor = running
            ? NSColor(calibratedRed: 0.4, green: 0.85, blue: 0.55, alpha: 1)
            : NSColor(calibratedWhite: 0.7, alpha: 1)
        launchButton.isEnabled = !running
        killButton.isEnabled = running
    }

    @objc func launchTapped() { onLaunch?(container) }
    @objc func killTapped() { onKill?(container) }
    @objc func settingsTapped() { onSettings?(container) }
    @objc func deleteTapped() { onDelete?(container) }
}

// MARK: - 主控制器

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var listContainer: FlippedView!
    var scroll: NSScrollView!
    var runningTasks: [String: Process] = [:]
    var imeWatchers: [String: Process] = [:]
    var imeLastMode: [String: Int] = [:]
    var rowViews: [String: ContainerRowView] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        dbg("didFinishLaunching \(ISO8601DateFormatter().string(from: Date()))")
        buildMenu()
        requestMicPermission()

        let W: CGFloat = 600, H: CGFloat = 400
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "SkyPort"
        w.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1)
        w.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1).cgColor

        let title = NSTextField(labelWithString: "SkyPort 容器")
        title.font = .systemFont(ofSize: 18, weight: .bold)
        title.textColor = .white
        title.frame = NSRect(x: 16, y: H - 42, width: 300, height: 24)
        content.addSubview(title)

        let addBtn = NSButton(title: "＋ 新建", target: self, action: #selector(newContainer))
        addBtn.bezelStyle = .rounded
        addBtn.font = .systemFont(ofSize: 12)
        addBtn.frame = NSRect(x: W - 86, y: H - 40, width: 70, height: 26)
        content.addSubview(addBtn)


        scroll = NSScrollView(frame: NSRect(x: 12, y: 12, width: W - 24, height: H - 68))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        listContainer = FlippedView(frame: NSRect(x: 0, y: 0, width: W - 40, height: 0))
        listContainer.wantsLayer = true
        scroll.documentView = listContainer
        content.addSubview(scroll)

        w.contentView = content
        w.standardWindowButton(.zoomButton)?.isEnabled = false
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.makeKeyAndOrderFront(nil)
        window = w

        rebuildList()

        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshRunningState()
        }

        if CommandLine.arguments.contains("--launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let first = ContainerStore.shared.items.first { self.launch(first) }
            }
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

    // MARK: 列表

    func rebuildList() {
        for v in listContainer.subviews { v.removeFromSuperview() }
        rowViews.removeAll()
        let width = window.frame.width - 24
        let rowH: CGFloat = 88, gap: CGFloat = 10
        var y: CGFloat = 0
        for (i, c) in ContainerStore.shared.items.enumerated() {
            let row = ContainerRowView(container: c, index: i, width: width)
            row.onLaunch = { [weak self] c in self?.launch(c) }
            row.onKill = { [weak self] c in self?.kill(c) }
            row.onSettings = { [weak self] c in self?.settings(c) }
            row.onDelete = { [weak self] c in self?.delete(c) }
            row.setRunning(runningTasks[c.id]?.isRunning == true)
            row.frame = NSRect(x: 0, y: y, width: width, height: rowH)
            listContainer.addSubview(row)
            rowViews[c.id] = row
            y += rowH + gap
        }
        let h = max(y, 10)
        listContainer.frame = NSRect(x: 0, y: 0, width: width, height: h)
    }

    func refreshRunningState() {
        for (id, row) in rowViews {
            row.setRunning(runningTasks[id]?.isRunning == true)
        }
    }

    // MARK: 动作

    /// 首次运行：把 App 内置运行时展开到 ~/Games/SkyPort（引擎 / wrapper / 补丁 / prefix 模板）
    func ensureRuntimeExpanded(_ done: @escaping (Bool) -> Void) {
        if detectRuntime() != nil { done(true); return }
        guard let R = bundledRuntime() else { done(false); return }
        dbg("expanding bundled runtime from \(R)")
        DispatchQueue.global().async {
            func copyItem(_ src: String, _ dst: String) {
                try? FileManager.default.createDirectory(
                    atPath: (dst as NSString).deletingLastPathComponent,
                    withIntermediateDirectories: true)
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                t.arguments = [src, dst]
                try? t.run(); t.waitUntilExit()
            }
            copyItem(R + "/Diagnostics/wine-build/engine-socketbuf",
                     appHome + "/Diagnostics/wine-build/engine-socketbuf")
            copyItem(R + "/Wrapper/SkyCN.app", appHome + "/Wrapper/SkyCN.app")
            copyItem(R + "/Patches", appHome + "/Patches")
            copyItem(R + "/prefix-template",
                     appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix-template")
            DispatchQueue.main.async { done(detectRuntime() != nil) }
        }
    }

    /// 确保容器 prefix 存在（从模板复制）
    @discardableResult
    func ensureContainerPrefix(_ c: Container) -> Bool {
        if exists(c.prefix + "/drive_c/Program Files/FeverGames/FeverGamesLauncher.exe") { return true }
        var template = appHome + "/Wrapper/SkyCN.app/Contents/SharedSupport/prefix-template"
        if !exists(template), let R = bundledRuntime() { template = R + "/prefix-template" }
        guard exists(template) else { return false }
        dbg("creating container prefix from template: \(c.prefix)")
        try? FileManager.default.createDirectory(atPath: (c.prefix as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        let t = Process()
        t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        t.arguments = [template, c.prefix]
        try? t.run(); t.waitUntilExit()
        let users = c.prefix + "/drive_c/users"
        let me = NSUserName()
        if !exists(users + "/" + me), exists(users + "/Sikarugir") {
            try? FileManager.default.createSymbolicLink(atPath: users + "/" + me,
                                                        withDestinationPath: "Sikarugir")
        }
        if !exists(c.prefix + "/dosdevices/z:") {
            try? FileManager.default.createSymbolicLink(atPath: c.prefix + "/dosdevices/z:",
                                                        withDestinationPath: "/")
        }
        return exists(c.prefix + "/drive_c/Program Files/FeverGames/FeverGamesLauncher.exe")
    }

    func delete(_ c: Container) {
        let alert = NSAlert()
        alert.messageText = "删除容器「\(c.name)」？"
        alert.informativeText = "将停止该容器进程并删除它的全部数据（含游戏与登录态），不可恢复。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        kill(c)
        DispatchQueue.global().async {
            let dir = (c.prefix as NSString).deletingLastPathComponent
            try? FileManager.default.removeItem(atPath: dir)
            DispatchQueue.main.async {
                ContainerStore.shared.items.removeAll { $0.id == c.id }
                ContainerStore.shared.save()
                self.rowViews[c.id]?.removeFromSuperview()
                self.rowViews[c.id] = nil
                self.runningTasks[c.id] = nil
                self.imeWatchers[c.id]?.terminate()
                self.imeWatchers[c.id] = nil
                self.rebuildList()
            }
        }
    }

    func launch(_ c: Container) {
        ensureRuntimeExpanded { ok in
            guard ok, let rt = detectRuntime() else {
                self.showAlert("运行时缺失", "运行时展开失败，请检查 App 内置资源。"); return
            }
            if self.runningTasks[c.id]?.isRunning == true { return }
            guard self.ensureContainerPrefix(c) else {
                self.showAlert("容器未就绪", "容器 prefix 创建失败（缺少模板）。"); return
            }
            self.startLauncher(c, rt: rt)
        }
    }

    func startLauncher(_ c: Container, rt: Runtime) {
        ensureSupportLibs(rt)
        applyDPISettings(prefix: c.prefix)
        let logPath = appHome + "/Logs/launcher-\(c.id).log"
        try? FileManager.default.createDirectory(atPath: appHome + "/Logs", withIntermediateDirectories: true)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: rt.wine)
        task.arguments = ["FeverGamesLauncher.exe"]
        task.currentDirectoryURL = URL(fileURLWithPath: c.prefix + "/drive_c/Program Files/FeverGames")
        task.environment = runtimeEnvironment(rt, winPrefix: c.prefix)
        FileManager.default.createFile(atPath: logPath, contents: nil)
        if let fh = FileHandle(forWritingAtPath: logPath) {
            task.standardOutput = fh; task.standardError = fh
        }
        do {
            try task.run()
            runningTasks[c.id] = task
            refreshRunningState()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.startIMEWatcher(c, rt: rt) }
        } catch {
            showAlert("启动失败", error.localizedDescription)
        }
    }

    func kill(_ c: Container) {
        runningTasks[c.id]?.terminate()
        runningTasks[c.id] = nil
        imeWatchers[c.id]?.terminate(); imeWatchers[c.id] = nil
        guard let rt = detectRuntime() else { return }
        let srv = rt.root + "/bin/wineserver"
        let t = Process()
        t.executableURL = URL(fileURLWithPath: srv)
        t.arguments = ["-k"]
        t.environment = runtimeEnvironment(rt, winPrefix: c.prefix)
        try? t.run()
        refreshRunningState()
    }

    func settings(_ c: Container) {
        let alert = NSAlert()
        alert.messageText = "容器设置"
        alert.informativeText = "重命名容器，或打开它的数据目录。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "打开目录")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = c.name
        alert.accessoryView = field
        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            var updated = c
            updated.name = field.stringValue.isEmpty ? c.name : field.stringValue
            ContainerStore.shared.update(updated)
            rebuildList()
        } else if resp == .alertSecondButtonReturn {
            NSWorkspace.shared.open(URL(fileURLWithPath: c.prefix))
        }
    }

    @objc func newContainer() {
        guard let rt = detectRuntime() else { showAlert("运行时缺失", "请先展开运行时"); return }
        let store = ContainerStore.shared
        let n = store.items.count
        let alert = NSAlert()
        alert.messageText = "新建容器"
        alert.informativeText = "将复制一份干净的 prefix（含启动器，不含游戏），用于多开。"
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = "容器 #\(n)"
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.isEmpty ? "容器 #\(n)" : field.stringValue
        let id = UUID().uuidString
        let prefix = containersRoot + "/" + id + "/prefix"
        let c = store.add(name: name, prefix: prefix)
        rebuildList()
        DispatchQueue.global().async {
            let src = (bundledRuntime() ?? "") + "/prefix-template"
            try? FileManager.default.createDirectory(atPath: containersRoot + "/" + id,
                                                     withIntermediateDirectories: true)
            if exists(src) {
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                t.arguments = [src, prefix]
                try? t.run(); t.waitUntilExit()
            }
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
            DispatchQueue.main.async {
                self.showAlert("容器已创建", "「\(c.name)」已准备好，启动后可在里面登录并下载游戏。")
            }
        }
    }

    // MARK: 辅助

    func ensureSupportLibs(_ rt: Runtime) {
        let tmp = "/tmp/libinotify.0.dylib"
        guard rt.isSikarugir, !exists(tmp) else { return }
        let base = rt.wrapperApp.map { $0 + "/Contents/Frameworks" } ?? (rt.root + "/Frameworks")
        let src = base + "/libinotify.0.dylib"
        if exists(src) { try? FileManager.default.copyItem(atPath: src, toPath: tmp) }
    }

    func applyDPISettings(prefix: String) {
        let marker = prefix + "/.skyport-dpi-applied"
        if exists(marker) { return }
        let regPath = prefix + "/user.reg"
        guard var text = try? String(contentsOfFile: regPath, encoding: .utf8) else { return }
        func ensure(_ section: String, _ key: String, _ value: String) {
            let header = "[" + section + "]"
            if let range = text.range(of: header) {
                let blockStart = range.upperBound
                var blockEnd = text.endIndex
                if let next = text.range(of: "\n[", range: blockStart..<text.endIndex) {
                    blockEnd = next.lowerBound
                }
                if !String(text[blockStart..<blockEnd]).contains("\"" + key + "\"") {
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
    }

    // MARK: 输入法自动切换（常驻 watchfocus 进程）

    func startIMEWatcher(_ c: Container, rt: Runtime) {
        if imeWatchers[c.id]?.isRunning == true { return }
        let ctlSrc = Bundle.main.bundlePath + "/Contents/Resources/skyport-ctl.exe"
        let ctlDst = c.prefix + "/drive_c/skyport-ctl.exe"
        if exists(ctlSrc) {
            try? FileManager.default.removeItem(atPath: ctlDst)
            try? FileManager.default.copyItem(atPath: ctlSrc, toPath: ctlDst)
        }
        guard exists(ctlDst) else { return }
        let w = Process()
        w.executableURL = URL(fileURLWithPath: rt.wine)
        w.arguments = ["C:\\skyport-ctl.exe", "watchfocus", "C:\\skyport-focus.txt", "250"]
        w.environment = runtimeEnvironment(rt, winPrefix: c.prefix)
        w.standardOutput = FileHandle.nullDevice
        w.standardError = FileHandle.nullDevice
        do { try w.run(); imeWatchers[c.id] = w } catch { return }
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.readFocus(c)
        }
    }

    func readFocus(_ c: Container) {
        let path = c.prefix + "/drive_c/skyport-focus.txt"
        guard let txt = try? String(contentsOfFile: path, encoding: .utf8),
              let first = txt.split(separator: " ").first, let mode = Int(first) else { return }
        if imeLastMode[c.id] == mode { return }
        imeLastMode[c.id] = mode
        switchInputSource(chinese: mode >= 2)
    }

    func switchInputSource(chinese: Bool) {
        let tool = Bundle.main.bundlePath + "/Contents/Resources/imeswitch"
        guard exists(tool) else { return }
        let t = Process()
        t.executableURL = URL(fileURLWithPath: tool)
        t.arguments = [chinese ? "com.apple.inputmethod.SCIM.ITABC" : "com.apple.keylayout.ABC"]
        try? t.run(); t.waitUntilExit()
    }

    func requestMicPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                dbg("microphone granted=\(granted)")
            }
        default: break
        }
    }

    func showAlert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
