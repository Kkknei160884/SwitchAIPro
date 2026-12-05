import AppKit
import Carbon
import Combine
import SwiftUI

final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var onEscapePressed: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

@MainActor
final class StatusBarController: NSObject, ObservableObject, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var panel: FloatingGlassPanel!
    private var hostingView: NSHostingView<AnyView>!

    let monitor = AgentMonitorService()
    let finderService = AntigravityFinderService()

    private let defaults = UserDefaults.standard
    private let kPinnedKey = "switchaipro.isPinnedAlwaysOnTop"
    private let kLiteArcKey = "switchaipro.isLiteArcMode"
    private let kFullOriginXKey = "switchaipro.fullOriginX"
    private let kFullOriginYKey = "switchaipro.fullOriginY"
    private let kHasFullOriginKey = "switchaipro.hasFullOrigin"
    private let kLiteOriginXKey = "switchaipro.liteOriginX"
    private let kLiteOriginYKey = "switchaipro.liteOriginY"
    private let kHasLiteOriginKey = "switchaipro.hasLiteOrigin"

    private static let fullPanelSize = NSSize(width: 416, height: 596)
    private static let liteArcPodSize = NSSize(width: 256, height: 78)

    /// High window level so Always-On-Top stays above ALL normal & floating task windows!
    private static let alwaysOnTopLevel = NSWindow.Level.statusBar

    @Published var appearancePreference: AppearancePreference = .system {
        didSet {
            panel?.appearance = appearancePreference.nsAppearance
            refreshHostingRoot()
        }
    }

    @Published var isPinnedToDesktop: Bool = false {
        didSet {
            defaults.set(isPinnedToDesktop, forKey: kPinnedKey)
            applyWindowBehavior()
            refreshHostingRoot()
        }
    }

    @Published var isLiteArcMode: Bool = false {
        didSet {
            defaults.set(isLiteArcMode, forKey: kLiteArcKey)
            morphPanelForMode(animated: true)
            refreshHostingRoot()
        }
    }

    @Published var isPanelVisible: Bool = false {
        didSet {
            refreshHostingRoot()
        }
    }

    private var isProgrammaticFrameChange = false
    private var cancellables = Set<AnyCancellable>()
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var hotKeyRef: EventHotKeyRef?

    override init() {
        super.init()
        self.isPinnedToDesktop = defaults.bool(forKey: kPinnedKey)
        self.isLiteArcMode = defaults.bool(forKey: kLiteArcKey)

        setupEditMenuForPasteSupport()
        setupStatusItem()
        setupPanel()
        bindStatusUpdates()
        registerGlobalHotKey()

        if isPinnedToDesktop || isLiteArcMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showPanel()
            }
        }
    }

    private func setupEditMenuForPasteSupport() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Switch AI Pro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let img = NSImage(systemSymbolName: "sparkles.tv.fill", accessibilityDescription: "Switch AI Pro")?
            .withSymbolConfiguration(config)
        img?.isTemplate = true
        button.image = img
        button.imagePosition = .imageLeading
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        button.title = " AI"
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func currentTargetSize() -> NSSize {
        isLiteArcMode ? Self.liteArcPodSize : Self.fullPanelSize
    }

    private func setupPanel() {
        let size = currentTargetSize()
        let contentRect = NSRect(origin: .zero, size: size)
        panel = FloatingGlassPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.isFloatingPanel = true
        // CRITICAL: Prevent AppKit NSPanel from auto-hiding when switching to another app!
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Always allow free dragging in BOTH Full Mode and Lite Mode!
        panel.isMovableByWindowBackground = true

        panel.onEscapePressed = { [weak self] in
            guard let self else { return }
            if !self.isPinnedToDesktop {
                self.closePanel()
            }
        }

        hostingView = NSHostingView(rootView: makeRootView())
        hostingView.frame = contentRect
        panel.contentView = hostingView

        applyWindowBehavior()
    }

    private func applyWindowBehavior() {
        guard let panel else { return }
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true

        if isPinnedToDesktop {
            // Keep strictly above ALL task windows across all Spaces & fullscreen apps!
            panel.level = Self.alwaysOnTopLevel
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            removeDismissMonitors()
        } else {
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            if isLiteArcMode {
                isLiteArcMode = false
            }
            if panel.isVisible {
                installDismissMonitors()
            }
        }
    }

    private func morphPanelForMode(animated: Bool) {
        guard let panel else { return }
        let targetSize = currentTargetSize()
        let oldFrame = panel.frame
        let screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var newX: CGFloat
        var newY: CGFloat

        if isLiteArcMode && defaults.bool(forKey: kHasLiteOriginKey) {
            newX = defaults.double(forKey: kLiteOriginXKey)
            newY = defaults.double(forKey: kLiteOriginYKey)
        } else if !isLiteArcMode && defaults.bool(forKey: kHasFullOriginKey) {
            newX = defaults.double(forKey: kFullOriginXKey)
            newY = defaults.double(forKey: kFullOriginYKey)
        } else {
            newX = oldFrame.midX - targetSize.width * 0.5
            newY = oldFrame.maxY - targetSize.height
        }

        newX = min(max(newX, screenFrame.minX + 8), screenFrame.maxX - targetSize.width - 8)
        newY = min(max(newY, screenFrame.minY + 8), screenFrame.maxY - targetSize.height - 8)

        let newFrame = NSRect(origin: NSPoint(x: newX, y: newY), size: targetSize)
        isProgrammaticFrameChange = true
        hostingView.frame = NSRect(origin: .zero, size: targetSize)

        if animated && panel.isVisible {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(newFrame, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.isProgrammaticFrameChange = false
                }
            })
        } else {
            panel.setFrame(newFrame, display: true)
            isProgrammaticFrameChange = false
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticFrameChange, let panel, panel.isVisible else { return }
        if isLiteArcMode {
            defaults.set(panel.frame.origin.x, forKey: kLiteOriginXKey)
            defaults.set(panel.frame.origin.y, forKey: kLiteOriginYKey)
            defaults.set(true, forKey: kHasLiteOriginKey)
        } else {
            defaults.set(panel.frame.origin.x, forKey: kFullOriginXKey)
            defaults.set(panel.frame.origin.y, forKey: kFullOriginYKey)
            defaults.set(true, forKey: kHasFullOriginKey)
        }
    }

    private func makeRootView() -> AnyView {
        let prefBinding = Binding<AppearancePreference>(
            get: { [weak self] in self?.appearancePreference ?? .system },
            set: { [weak self] newVal in self?.appearancePreference = newVal }
        )
        let pinBinding = Binding<Bool>(
            get: { [weak self] in self?.isPinnedToDesktop ?? false },
            set: { [weak self] newVal in self?.isPinnedToDesktop = newVal }
        )
        let liteBinding = Binding<Bool>(
            get: { [weak self] in self?.isLiteArcMode ?? false },
            set: { [weak self] newVal in self?.isLiteArcMode = newVal }
        )

        return AnyView(
            MainPanelView(
                monitor: monitor,
                finderService: finderService,
                appearancePreference: prefBinding,
                isPinnedToDesktop: pinBinding,
                isLiteArcMode: liteBinding,
                isPanelVisible: isPanelVisible,
                onSwitchAgentCompleted: { [weak self] in
                    guard let self else { return }
                    if !self.isPinnedToDesktop {
                        self.closePanel()
                    }
                },
                onQuitApp: { NSApp.terminate(nil) }
            )
        )
    }

    private func refreshHostingRoot() {
        hostingView?.rootView = makeRootView()
    }

    private func bindStatusUpdates() {
        Publishers.CombineLatest(monitor.$agents, monitor.$memory)
            .receive(on: RunLoop.main)
            .sink { [weak self] agents, mem in
                self?.updateMenuBarTitle(agents: agents, memory: mem)
            }
            .store(in: &cancellables)
    }

    private func updateMenuBarTitle(agents: [RunningAgent], memory: SystemMemorySnapshot) {
        guard let button = statusItem.button else { return }
        let runningCount = agents.filter { $0.state.isExecuting }.count
        let doneCount = agents.filter { $0.state.isCompleted }.count
        let memPercent = Int((memory.usageRatio * 100.0).rounded())

        if runningCount > 0 {
            button.title = " \(runningCount)运行 · \(memPercent)%"
        } else if doneCount > 0 {
            button.title = " ✓\(doneCount) · \(memPercent)%"
        } else {
            button.title = " \(agents.count) · \(memPercent)%"
        }
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePanel()
            return
        }

        if event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: panel.isVisible ? "隐藏窗口" : "显示 Switch AI Pro", action: #selector(togglePanelAction), keyEquivalent: "")

            let pinItem = NSMenuItem(
                title: isPinnedToDesktop ? "取消最上层置顶" : "固定在所有任务最上层",
                action: #selector(togglePinAction),
                keyEquivalent: "p"
            )
            menu.addItem(pinItem)

            let liteItem = NSMenuItem(
                title: isLiteArcMode ? "切回完整面板" : "切换为 Lite 四图标圆弧小窗",
                action: #selector(toggleLiteArcAction),
                keyEquivalent: "l"
            )
            menu.addItem(liteItem)

            menu.addItem(NSMenuItem.separator())
            menu.addItem(withTitle: "在访达打开 Antigravity (.gemini)", action: #selector(openGeminiFolderAction), keyEquivalent: "")
            menu.addItem(withTitle: "在访达打开 Scratch 工作区", action: #selector(openScratchFolderAction), keyEquivalent: "")
            menu.addItem(NSMenuItem.separator())
            menu.addItem(withTitle: "退出 Switch AI Pro", action: #selector(quitAction), keyEquivalent: "q")
            for item in menu.items { item.target = self }
            statusItem.menu = menu
            sender.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePanel()
        }
    }

    @objc private func togglePanelAction() { togglePanel() }

    @objc private func togglePinAction() {
        isPinnedToDesktop.toggle()
        if isPinnedToDesktop && !panel.isVisible {
            showPanel()
        }
    }

    @objc private func toggleLiteArcAction() {
        if !isPinnedToDesktop {
            isPinnedToDesktop = true
        }
        isLiteArcMode.toggle()
        if !panel.isVisible {
            showPanel()
        }
    }

    @objc private func openGeminiFolderAction() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity")
        finderService.openInFinder(url)
    }

    @objc private func openScratchFolderAction() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/scratch")
        finderService.openInFinder(url)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    func togglePanel() {
        if panel.isVisible {
            closePanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        monitor.refreshNow()
        finderService.reloadAll()

        let panelSize = currentTargetSize()
        isProgrammaticFrameChange = true
        hostingView.frame = NSRect(origin: .zero, size: panelSize)

        let screen = NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: visibleFrame.maxX - panelSize.width - 18, y: visibleFrame.maxY - panelSize.height - 10)

        if isLiteArcMode && defaults.bool(forKey: kHasLiteOriginKey) {
            origin = NSPoint(
                x: min(max(defaults.double(forKey: kLiteOriginXKey), visibleFrame.minX + 8), visibleFrame.maxX - panelSize.width - 8),
                y: min(max(defaults.double(forKey: kLiteOriginYKey), visibleFrame.minY + 8), visibleFrame.maxY - panelSize.height - 8)
            )
        } else if !isLiteArcMode && isPinnedToDesktop && defaults.bool(forKey: kHasFullOriginKey) {
            origin = NSPoint(
                x: min(max(defaults.double(forKey: kFullOriginXKey), visibleFrame.minX + 8), visibleFrame.maxX - panelSize.width - 8),
                y: min(max(defaults.double(forKey: kFullOriginYKey), visibleFrame.minY + 8), visibleFrame.maxY - panelSize.height - 8)
            )
        } else if let button = statusItem.button,
                  let btnWindow = button.window {
            let btnFrameInScreen = btnWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let targetScreen = btnWindow.screen ?? screen
            let vf = targetScreen?.visibleFrame ?? visibleFrame
            var x = btnFrameInScreen.midX - panelSize.width * 0.5
            x = min(max(x, vf.minX + 10), vf.maxX - panelSize.width - 10)
            let y = btnFrameInScreen.minY - panelSize.height - 8
            origin = NSPoint(x: x, y: y)
        }

        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
        isProgrammaticFrameChange = false
        panel.alphaValue = 0.0
        isPanelVisible = true
        applyWindowBehavior()
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = 1.0
        }

        if !isPinnedToDesktop {
            installDismissMonitors()
        } else {
            removeDismissMonitors()
        }
    }

    func closePanel() {
        guard panel.isVisible else { return }
        removeDismissMonitors()
        isPanelVisible = false

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.panel.orderOut(nil)
            }
        })
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        guard !isPinnedToDesktop else { return }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPinnedToDesktop else { return }
                self.closePanel()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 && !self.isPinnedToDesktop {
                self.closePanel()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    // MARK: - Global Hotkey: Control + Option + Space

    private static weak var sharedHotKeyOwner: StatusBarController?

    private func registerGlobalHotKey() {
        Self.sharedHotKeyOwner = self

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handler: EventHandlerUPP = { _, _, _ -> OSStatus in
            DispatchQueue.main.async {
                StatusBarController.sharedHotKeyOwner?.togglePanel()
            }
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, nil, nil)

        let hotKeyID = EventHotKeyID(signature: OSType(0x53574149), id: 1) // 'SWAI'
        let modifiers = UInt32(controlKey | optionKey)
        RegisterEventHotKey(
            UInt32(kVK_Space),
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusController = StatusBarController()

        if CommandLine.arguments.contains("--pin-desktop") {
            statusController?.isPinnedToDesktop = true
        }
        if CommandLine.arguments.contains("--lite-mode") {
            statusController?.isPinnedToDesktop = true
            statusController?.isLiteArcMode = true
        }
        if CommandLine.arguments.contains("--open-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.statusController?.showPanel()
            }
        }
    }
}

@main
struct SwitchAIProMain {
    static func main() {
        if CommandLine.arguments.contains("--dump-status") {
            Task { @MainActor in
                let mon = AgentMonitorService()
                let finder = AntigravityFinderService()
                try? await Task.sleep(nanoseconds: 900_000_000)
                print("=== DETECTED AGENTS (\(mon.agents.count)) ===")
                for a in mon.agents {
                    print(" - [\(a.kind.rawValue)] \(a.name) | mem=\(a.formattedMemory) | procs=\(a.processCount) | state=\(a.state)")
                }
                print("=== MATCHED PROJECT GROUPS (\(finder.projectGroups.count)) ===")
                for g in finder.projectGroups.prefix(6) {
                    let convTitles = g.conversations.map(\.title).joined(separator: "; ")
                    print(" - 📁 \(g.projectName) -> [\(convTitles)]")
                }
                exit(0)
            }
            RunLoop.main.run()
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
