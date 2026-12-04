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

import Darwin

/// Unix domain socket 是否真的可连接（用于区分残留套接字文件）
func unixSocketAlive(_ path: String) -> Bool {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    let cap = MemoryLayout.size(ofValue: addr.sun_path)
    guard bytes.count < cap else { return false }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        raw.copyBytes(from: bytes)
    }
    let len = socklen_t(MemoryLayout<sockaddr_un>.size)
    let rc = withUnsafePointer(to: &addr) { p -> Int32 in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) }
    }
    return rc == 0
}

/// 该容器 prefix 是否有活跃的 wineserver（连接其套接字判断，避免残留文件误判）
func wineserverRunning(_ c: Container) -> Bool {
    var st = stat()
    guard stat(c.prefix, &st) == 0 else { return false }
    let token = String(st.st_ino, radix: 16)
    let dir = "/tmp/.wine-\(getuid())"
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return false }
    for f in files where f.hasSuffix("-" + token) {
        // Wine 11 的 server 目录结构：server-<dev>-<inode>/socket
        if unixSocketAlive(dir + "/" + f + "/socket") { return true }
    }
    return false
}

// MARK: - 容器

struct Container: Codable {
    var id: String
    var name: String
    var prefix: String
    var createdAt: Double
    var resolution: String? = nil   // native | 2560x1440 | 1920x1080
}

enum RenderResolution: String, CaseIterable {
    case native = "native"
    case qhd = "2560x1440"
    case fhd = "1920x1080"

    var title: String {
        switch self {
        case .native: return "最高渲染"
        case .qhd:    return "高等渲染"
        case .fhd:    return "中等渲染"
        }
    }
    var shortTitle: String { title }
    var size: (Int, Int)? {
        switch self {
        case .native: return nil
        case .qhd:    return (2560, 1440)
        case .fhd:    return (1920, 1080)
        }
    }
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
            renameLegacyContainers()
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
        renameLegacyContainers()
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

    /// 旧命名「容器 #N」统一迁移为 Sky #NNN
    private func renameLegacyContainers() {
        var changed = false
        var n = 1
        for i in items.indices {
            if items[i].name.hasPrefix("容器 #") {
                items[i].name = "Sky #\(String(format: "%03d", n))"
                changed = true
            }
            n += 1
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

final class PillButton: NSButton {
    var fillColor: NSColor = NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 1)
    var textColor: NSColor = .white

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        let path = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        (isEnabled ? fillColor : fillColor.withAlphaComponent(0.22)).setFill()
        path.fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: isEnabled ? textColor : NSColor.white.withAlphaComponent(0.35)
        ]
        let ts = title.size(withAttributes: attrs)
        title.draw(at: NSPoint(x: (r.width - ts.width) / 2,
                               y: (r.height - ts.height) / 2),
                   withAttributes: attrs)
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - 容器行视图

final class ContainerRowView: NSView {
    let container: Container
    let index: Int
    var onToggle: ((Container) -> Void)?
    var onMore: ((Container, String) -> Void)?

    private let nameLabel = NSTextField(labelWithString: "")
    private let resLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let thumb = NSImageView()
    private let toggleButton = PillButton()
    private let moreButton = NSPopUpButton(frame: .zero, pullsDown: true)

    init(container: Container, index: Int, width: CGFloat) {
        self.container = container
        self.index = index
        let h: CGFloat = 78
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        wantsLayer = true

        thumb.image = placeholderThumbnail(index: index, size: NSSize(width: 84, height: 48))
        thumb.frame = NSRect(x: 8, y: (h - 48) / 2, width: 84, height: 48)
        thumb.imageScaling = .scaleAxesIndependently
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 7
        thumb.layer?.masksToBounds = true
        addSubview(thumb)

        nameLabel.stringValue = container.name
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: 102, y: h - 26, width: width - 340, height: 18)
        addSubview(nameLabel)

        let res = RenderResolution(rawValue: container.resolution ?? "native") ?? .native
        resLabel.stringValue = res.title
        resLabel.font = .systemFont(ofSize: 10, weight: .medium)
        resLabel.textColor = NSColor(calibratedWhite: 0.62, alpha: 1)
        resLabel.frame = NSRect(x: 102, y: h - 44, width: 160, height: 14)
        addSubview(resLabel)

        statusLabel.stringValue = "○ 未启动"
        statusLabel.font = .systemFont(ofSize: 10, weight: .medium)
        statusLabel.textColor = NSColor(calibratedWhite: 0.62, alpha: 1)
        statusLabel.frame = NSRect(x: 102, y: 10, width: 140, height: 14)
        addSubview(statusLabel)

        // 更多（下拉菜单）
        moreButton.pullsDown = true
        moreButton.addItem(withTitle: "更多")
        for t in ["设置", "访问", "复制", "删除"] { moreButton.addItem(withTitle: t) }
        moreButton.font = .systemFont(ofSize: 11)
        moreButton.target = self
        moreButton.action = #selector(moreChanged)
        moreButton.frame = NSRect(x: width - 8 - 58, y: (h - 26) / 2, width: 58, height: 26)
        addSubview(moreButton)

        toggleButton.title = "启动"
        toggleButton.fillColor = NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.98, alpha: 1)
        toggleButton.textColor = .white
        toggleButton.target = self
        toggleButton.action = #selector(toggleTapped)
        toggleButton.frame = NSRect(x: width - 8 - 58 - 8 - 64, y: (h - 26) / 2, width: 64, height: 26)
        addSubview(toggleButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }

    func setRunning(_ running: Bool) {
        statusLabel.stringValue = running ? "● 启动中" : "○ 未启动"
        statusLabel.textColor = running
            ? NSColor(calibratedRed: 0.4, green: 0.85, blue: 0.55, alpha: 1)
            : NSColor(calibratedWhite: 0.62, alpha: 1)
        toggleButton.title = running ? "停止" : "启动"
        toggleButton.fillColor = running
            ? NSColor(calibratedWhite: 0.28, alpha: 1)
            : NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.98, alpha: 1)
    }

    @objc func toggleTapped() { onToggle?(container) }

    @objc func moreChanged() {
        let title = moreButton.titleOfSelectedItem ?? ""
        if ["设置", "访问", "复制", "删除"].contains(title) {
            onMore?(container, title)
        }
        moreButton.selectItem(at: 0)
    }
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

        let W: CGFloat = 600, H: CGFloat = 240
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "Sky for Mac"
        w.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1)
        w.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1).cgColor

        let title = NSTextField(labelWithString: "Sky for Mac")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = NSColor(calibratedWhite: 0.85, alpha: 1)
        title.frame = NSRect(x: 14, y: H - 30, width: 240, height: 18)
        content.addSubview(title)

        let addBtn = NSButton(title: "＋添加", target: self, action: #selector(newContainer))
        addBtn.bezelStyle = .rounded
        addBtn.font = .systemFont(ofSize: 12)
        addBtn.frame = NSRect(x: W - 82, y: H - 32, width: 68, height: 22)
        content.addSubview(addBtn)


        scroll = NSScrollView(frame: NSRect(x: 10, y: 8, width: W - 20, height: H - 46))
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

        if CommandLine.arguments.contains("--selftest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.runSelfTest() }
        }
        if CommandLine.arguments.contains("--launch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let first = ContainerStore.shared.items.first { self.launch(first) }
            }
        }
    }

    func runSelfTest() {
        let all = ContainerStore.shared.items
        guard !all.isEmpty else { dbg("selftest: 没有容器"); NSApp.terminate(nil); return }
        var queue = Array(all.prefix(3))
        func next() {
            guard let c = queue.first else { dbg("selftest: done"); NSApp.terminate(nil); return }
            queue.removeFirst()
            dbg("selftest: 打开容器 \(c.name) prefix=\(c.prefix)")
            self.launch(c)
            DispatchQueue.main.asyncAfter(deadline: .now() + 28) {
                let running = wineserverRunning(c)
                dbg("selftest: \(c.name) running=\(running)")
                self.kill(c)
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    dbg("selftest: \(c.name) runningAfterKill=\(wineserverRunning(c))")
                    next()
                }
            }
        }
        next()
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
        let width = window.frame.width - 20
        let rowH: CGFloat = 78, gap: CGFloat = 8
        var y: CGFloat = 0
        for (i, c) in ContainerStore.shared.items.enumerated() {
            let row = ContainerRowView(container: c, index: i, width: width)
            row.onToggle = { [weak self] c in self?.toggle(c) }
            row.onMore = { [weak self] c, action in
                switch action {
                case "设置": self?.settings(c)
                case "访问": NSWorkspace.shared.open(URL(fileURLWithPath: c.prefix))
                case "复制": self?.clone(c)
                case "删除": self?.delete(c)
                default: break
                }
            }
            row.setRunning(wineserverRunning(c))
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
            guard let c = ContainerStore.shared.items.first(where: { $0.id == id }) else { continue }
            row.setRunning(wineserverRunning(c))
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
        dbg("delete: confirmed for \(c.name) \(c.prefix)")
        kill(c)
        DispatchQueue.global().async {
            let dir = (c.prefix as NSString).deletingLastPathComponent
            // 安全策略：只处置 ~/Documents/SkyPort 下、且不是根目录的容器
            let safe = dir.hasPrefix(containersRoot + "/") && dir != containersRoot
            if safe {
                let trash = containersRoot + "/.trash"
                try? FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
                let stamp = String(Int(Date().timeIntervalSince1970))
                let dest = trash + "/" + (dir as NSString).lastPathComponent + "-" + stamp
                try? FileManager.default.moveItem(atPath: dir, toPath: dest)
            } else {
                dbg("delete: 拒绝删除非容器目录 \(dir)")
            }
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
        let res = RenderResolution(rawValue: c.resolution ?? "native") ?? .native
        let task = Process()
        task.executableURL = URL(fileURLWithPath: rt.wine)
        if let (w, h) = res.size {
            let desktop = "SkyPort_" + c.id.prefix(8)
            task.arguments = ["explorer", "/desktop=\(desktop),\(w)x\(h)",
                              "C:\\Program Files\\FeverGames\\FeverGamesLauncher.exe"]
        } else {
            task.arguments = ["FeverGamesLauncher.exe"]
        }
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

    func toggle(_ c: Container) {
        if wineserverRunning(c) { kill(c) } else { launch(c) }
    }

    func clone(_ c: Container, confirm: Bool = true) {
        if confirm {
        let alert = NSAlert()
        alert.messageText = "复制容器「\(c.name)」？"
        alert.informativeText = "将完整克隆该容器（含游戏与账号数据，占用空间较大）。"
        alert.addButton(withTitle: "复制")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let store = ContainerStore.shared
        var idx = 1
        let used = Set(store.items.map { $0.name })
        while used.contains("Sky #\(String(format: "%03d", idx))") { idx += 1 }
        let newName = "Sky #\(String(format: "%03d", idx)) 副本"
        let id = UUID().uuidString
        let prefix = containersRoot + "/" + id + "/prefix"
        let rec = store.add(name: newName, prefix: prefix)
        store.update(rec)
        rebuildList()
        guard c.prefix.hasPrefix(containersRoot + "/") else {
            showAlert("无法复制", "旧路径容器请先迁移到 ~/Documents/SkyPort。")
            return
        }
        let srcDir = (c.prefix as NSString).deletingLastPathComponent
        DispatchQueue.global().async {
            try? FileManager.default.createDirectory(atPath: containersRoot + "/" + id,
                                                     withIntermediateDirectories: true)
            let t = Process()
            t.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            t.arguments = [srcDir, containersRoot + "/" + id]
            try? t.run(); t.waitUntilExit()
            // ditto 会复制为 <id>/<原目录名>，需要整理为 <id>/prefix
            let inner = containersRoot + "/" + id + "/" + ((srcDir as NSString).lastPathComponent)
            if exists(inner), !exists(prefix) {
                try? FileManager.default.moveItem(atPath: inner, toPath: prefix)
            }
            if confirm {
                DispatchQueue.main.async {
                    self.showAlert("复制完成", "「\(newName)」已创建。")
                }
            }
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
        var env = runtimeEnvironment(rt, winPrefix: c.prefix)
        let fw = rt.wrapperApp.map { $0 + "/Contents/Frameworks" } ?? (rt.root + "/Frameworks")
        env["DYLD_FALLBACK_LIBRARY_PATH"] = [fw, rt.root + "/lib", rt.root + "/lib64",
                                             "/usr/lib", "/usr/libexec", "/usr/lib/system"]
            .joined(separator: ":")
        t.environment = env
        try? t.run()
        t.waitUntilExit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refreshRunningState() }
    }

    func settings(_ c: Container) {
        let alert = NSAlert()
        alert.messageText = "容器设置"
        alert.informativeText = "修改名称与渲染分辨率（默认最高）。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "打开目录")
        alert.addButton(withTitle: "取消")

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 72))
        let nameField = NSTextField(frame: NSRect(x: 0, y: 46, width: 280, height: 24))
        nameField.stringValue = c.name
        box.addSubview(nameField)

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 10, width: 280, height: 26), pullsDown: false)
        for r in RenderResolution.allCases { popup.addItem(withTitle: r.title) }
        let current = RenderResolution(rawValue: c.resolution ?? "native") ?? .native
        popup.selectItem(at: RenderResolution.allCases.firstIndex(of: current) ?? 0)
        box.addSubview(popup)
        alert.accessoryView = box

        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            var updated = c
            updated.name = nameField.stringValue.isEmpty ? c.name : nameField.stringValue
            updated.resolution = RenderResolution.allCases[popup.indexOfSelectedItem].rawValue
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
        let used = Set(store.items.map { $0.name })
        var idx = 1
        while used.contains("Sky #\(String(format: "%03d", idx))") { idx += 1 }
        let defaultName = "Sky #\(String(format: "%03d", idx))"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultName
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.isEmpty ? defaultName : field.stringValue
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
