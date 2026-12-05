import ChumCore
import AppKit
import KeyboardShortcuts
import SwiftUI
import Combine

extension Notification.Name {
    static let openSettings = Notification.Name("ChumOpenSettings")
}

final class LauncherController: NSObject, NSWindowDelegate {
    static let shared = LauncherController()

    private var panel: LauncherPanel?
    /// The workspace tool the panel was last closed on — AI Chat or Scratchpad,
    /// the two categories that hold an ongoing conversation/note. A plain open
    /// resumes there; lookup categories (apps, clipboard, snippets, commands,
    /// colors, shortcuts, Chum) are fire-and-forget and always open on the tools
    /// panel. Leaving a workspace tool with Esc clears it (`close()` only
    /// records what is showing), so closing from the tools panel stays there.
    private var lastWorkspaceCategory: LauncherViewModel.Category?
    private let viewModel = LauncherViewModel()
    private var target: WindowRef?
    private var keyMonitor: Any?
    private var resizeCancellable: AnyCancellable?
    private var appsUpdateObserver: NSObjectProtocol?
    private var aliasesUpdateObserver: NSObjectProtocol?
    /// The panel's top edge in screen coordinates, captured when it opens.
    /// Every resize anchors to it (the panel grows/shrinks downward), so the
    /// search field — which sits at the top — cannot drift while switching
    /// tools.
    private var panelTop: CGFloat?
    private var lastTargetFrame: NSRect?
    private var applyingContentSize = false
    /// The content's last reported ideal size, tagged with its category.
    private var lastIntrinsic: LauncherIntrinsicSize?
    /// The content's last reported laid-out size. The window follows it on
    /// every change (see `contentSizeDidChange`), so the panel's size and the
    /// material's size are the same number by construction.
    private var lastContentSize: CGSize?

    override private init() {
        super.init()
        // Apps installed while Chum runs: the scanner's directory watcher
        // refreshes the cache in the background; if the panel is open, pick
        // up the new items live, otherwise the next open reads the fresh cache.
        appsUpdateObserver = NotificationCenter.default.addObserver(
            forName: AppScanner.appsDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.panel?.isVisible == true else { return }
            self.viewModel.items = self.makeItems()
        }
        // Alias edits from the options modal re-index the launcher once per
        // typing burst (AliasesStore debounces the notification).
        aliasesUpdateObserver = NotificationCenter.default.addObserver(
            forName: AliasesStore.aliasesDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.panel?.isVisible == true else { return }
            self.viewModel.items = self.makeItems()
        }
    }

    func toggle() {
        if panel?.isVisible == true {
            close()
        } else {
            show()
        }
    }

    /// Builds the panel — `NSHostingView` plus the whole SwiftUI graph —
    /// without showing it. First-open latency is otherwise paid inside the
    /// first `show()`, i.e. on the first hotkey press after launch.
    func prewarm() {
        _ = ensurePanel()
    }

    /// Opens the launcher on the tools panel (nil) or directly on a category
    /// (tool hotkeys). The category is applied BEFORE the panel is sized: the
    /// preflight measurement must see the final content — sizing the reset
    /// state first left the panel at bare-search height until the content's
    /// geometry caught up.
    func show(_ category: LauncherViewModel.Category? = nil) {
        // Re-anchor on the screen the panel is about to open on.
        panelTop = nil
        // A fresh open derives the height from the content again; a switch
        // while the panel is already up keeps the current height so the new
        // category can animate to its own.
        if panel?.isVisible != true {
            viewModel.panelHeight = nil
        }
        target = WindowManipulator.frontmostWindow()
        viewModel.items = makeItems()
        viewModel.reset()
        // A tool hotkey passes its category; a plain open resumes the workspace
        // tool it was closed on (AI Chat / Scratchpad), else lands on the tools
        // panel, which is what `reset()` already selects.
        if let targetCategory = category ?? lastWorkspaceCategory, targetCategory != .all {
            viewModel.selectCategory(targetCategory)
        }

        let panel = ensurePanel()
        // A stale frame from the previous session (e.g. a one-row search
        // result) must never leak into this open.
        lastTargetFrame = nil
        measureAndFit()
        panel.makeKeyAndOrderFront(nil)
        // The sync measurement above can reflect the PRE-change layout when
        // the panel already existed (the hosting view hadn't applied the
        // reset/category switch yet) — the clipboard-hotkey "opens on an
        // empty search box" symptom. Once the panel is visible the content's
        // own geometry callback is authoritative, so this is only a fallback
        // for the first frame.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel?.isVisible == true else { return }
            self.measureAndFit()
        }
    }

    func showClipboard() {
        if panel?.isVisible == true, viewModel.selectedCategory == .clipboard {
            close()
        } else {
            show(.clipboard)
        }
    }

    func showScratchpad() {
        if panel?.isVisible == true, viewModel.selectedCategory == .scratchpad {
            close()
        } else {
            show(.scratchpad)
        }
    }

    private func makeItems() -> [LauncherItem] {
        var items: [LauncherItem] = []
        items.append(contentsOf: CommandStore.shared.commands.map { command in
            .command(command, hotkeyName: HotkeyManager.name(for: command.id))
        })
        items.append(contentsOf: WindowAction.all.map { action in
            .command(action.command, hotkeyName: HotkeyManager.actionName(action.id))
        })
        items.append(contentsOf: AppShortcutStore.shared.validShortcuts.filter { $0.kind != .app }.map { shortcut in
            .appShortcut(shortcut, hotkeyName: HotkeyManager.appJumpName(for: shortcut.id))
        })
        items.append(contentsOf: installedAppItems())
        items.append(contentsOf: LauncherAction.allCases.map { .launcherAction($0) })
        items.append(contentsOf: SnippetStore.shared.validSnippets.map { .snippetEntry($0) })
        items.append(contentsOf: ClipboardStore.shared.items.map { .clipboardEntry($0) })
        items.append(contentsOf: ColorStore.shared.colors.map { .colorEntry($0) })
        // Text transforms are not indexed here: they are not a category, so
        // the tools panel builds its transform rows straight from
        // `AppSettings.orderedTransforms` (see toolsPanelMatches).
        return items
    }

    private func installedAppItems() -> [LauncherItem] {
        let appShortcuts = AppShortcutStore.shared.validShortcuts.filter { $0.kind == .app }
        let shortcutByBundleID = Dictionary(uniqueKeysWithValues: appShortcuts.compactMap { s in
            s.bundleIdentifier.map { ($0, s) }
        })
        let shortcutByPath = Dictionary(uniqueKeysWithValues: appShortcuts.compactMap { s in
            s.bundleURL.map { ($0.path, s) }
        })

        return AppScanner.cachedApps().map { app in
            let existingShortcut = shortcutByBundleID[app.bundleIdentifier ?? ""]
                ?? shortcutByPath[app.bundleURL.path]
            let hotkeyName: KeyboardShortcuts.Name
            if let existingShortcut {
                hotkeyName = HotkeyManager.appJumpName(for: existingShortcut.id)
            } else {
                hotkeyName = KeyboardShortcuts.Name("installedApp.\(app.id)")
            }
            return LauncherItem.installedApp(app, hotkeyName: hotkeyName)
        }
    }

    func close() {
        switch viewModel.selectedCategory {
        case .aiChat, .scratchpad:
            lastWorkspaceCategory = viewModel.selectedCategory
        default:
            lastWorkspaceCategory = nil
        }
        panel?.orderOut(nil)
    }

    /// Entering the transformer captures the selection: Accessibility first
    /// (works while the panel is open), pasteboard borrow as fallback — the
    /// panel is hidden for the synthetic Cmd+C, since posted keyboard events
    /// go to the app owning the key window, which is Chum while the panel
    /// is up. The panel is brought back when the fallback completes.
    func enterTextTransformer() {
        viewModel.beginTextTransformerCapture()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let axText = TextTransformerController.shared.axSelectedText()
            if let axText, !axText.isEmpty {
                DispatchQueue.main.async {
                    self.finishTransformerCapture(axText)
                }
                return
            }
            DispatchQueue.main.async {
                self.panel?.orderOut(nil)
            }
            TextTransformerController.shared.captureViaPasteboard { [weak self] text in
                DispatchQueue.main.async {
                    self?.panel?.makeKeyAndOrderFront(nil)
                    self?.finishTransformerCapture(text)
                }
            }
        }
    }

    private func finishTransformerCapture(_ text: String?) {
        viewModel.finishTextTransformerCapture(text)
    }

    func showTextTransformer() {
        if panel?.isVisible == true, viewModel.selectedCategory == .textTransformer {
            close()
        } else {
            show(.textTransformer)
        }
    }

    func showAIChat() {
        if panel?.isVisible == true, viewModel.selectedCategory == .aiChat {
            close()
        } else {
            show(.aiChat)
        }
    }

    func showColorPicker() {
        if panel?.isVisible == true, viewModel.selectedCategory == .colorPicker {
            close()
        } else {
            show(.colorPicker)
        }
    }

    /// The system eyedropper: saves the picked color and reopens the
    /// launcher on the saved-colors list (newest on top). The panel is
    /// closed before this runs — the sampler samples the screen.
    func pickColorFromScreen() {
        NSColorSampler().show { [weak self] color in
            guard let self, let color else { return } // nil = cancelled
            let hex = ColorStore.hexString(from: color)
            ColorStore.shared.add(hex: hex)
            HUD.show("Saved \(hex)")
            self.show(.colorPicker)
        }
    }

    /// Applies the highlighted transformation to the captured selection:
    /// closes the panel first (the target app stays frontmost — the panel
    /// is non-activating), then replaces the selection and shows feedback.
    func applySelectedTransform() {
        guard viewModel.selectedCategory == .textTransformer,
              let transform = viewModel.selectedTransform() else { return }
        let text = viewModel.transformerText
        close()
        TextTransformerController.shared.apply(transform, to: text)
        HUD.show("Selection replaced")
    }

    /// A transform row activated straight from the main search — no tool
    /// view or preview: the panel is closed first (the target app stays
    /// frontmost and the synthetic Cmd+V/C reach it), then the selection is
    /// captured and replaced in one pass.
    private func applyTransformDirectly(_ transform: TextTransform) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let axText = TextTransformerController.shared.axSelectedText()
            if let axText, !axText.isEmpty {
                DispatchQueue.main.async {
                    self.finishDirectTransform(transform, text: axText)
                }
                return
            }
            // The panel is already closed, so the tool's pasteboard-capture
            // fallback (synthetic Cmd+C) works unchanged.
            TextTransformerController.shared.captureViaPasteboard { [weak self] captured in
                self?.finishDirectTransform(transform, text: captured)
            }
        }
    }

    private func finishDirectTransform(_ transform: TextTransform, text: String?) {
        guard let text, !text.isEmpty else {
            HUD.show("Nothing selected")
            return
        }
        TextTransformerController.shared.apply(transform, to: text)
        HUD.show("Selection replaced")
    }

    func handleEscape() {
        if viewModel.selectedCategory != .all {
            // From a tool or category, back to the All search.
            viewModel.selectCategory(.all)
        } else if !viewModel.query.trimmingCharacters(in: .whitespaces).isEmpty {
            // A typed search: clear it back to the main (empty or tools)
            // view — not straight out of the launcher.
            viewModel.query = ""
        } else {
            // Empty search: close immediately.
            close()
        }
    }

    /// Rebuilds the launcher item list after a store change (adding or
    /// removing a shortcut from the options modal).
    func refreshItems() {
        viewModel.items = makeItems()
    }

    /// Cmd+K (or the row context menu) opens the options modal on the
    /// highlighted row: favorites, add-as-shortcut, hotkey editing, and
    /// snippet editing without a trip to Settings.
    private func showOptionsForSelectedItem() {
        guard viewModel.selectedCategory != .scratchpad,
              let item = viewModel.selectedItem(),
              viewModel.isFavoritable(item) else { return }
        viewModel.openOptions(for: item.id)
    }

    /// Closes the launcher and opens Settings on the Snippets tab — the
    /// handoff from the Add New Snippet row and the options modal's
    /// "Edit in Settings…".
    func openSnippetsSettings() {
        close()
        SettingsWindow.pendingSection = .snippets
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    /// The Shortcuts tool's "Add New Shortcut" row: shortcuts are created
    /// and recorded in Settings, so this hands off to that tab. Clears any
    /// pending selection so the tab opens on the plain list rather than
    /// jumping to whatever the last "Add as Shortcut" handoff selected.
    /// Settings → AI Chat: the composer's model chip hands off here for free
    /// text model ids.
    func openAISettings() {
        close()
        SettingsWindow.pendingSection = .aiChat
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    func openShortcutsSettings() {
        close()
        SettingsWindow.pendingShortcutID = nil
        SettingsWindow.pendingSection = .shortcuts
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    /// Closes the launcher and opens Settings on the Shortcuts tab with the
    /// given shortcut selected — the "continue in Settings" handoff from
    /// the options modal's Add as Shortcut.
    func openSettingsRevealingShortcut(_ shortcutID: UUID) {
        close()
        SettingsWindow.pendingSection = .shortcuts
        SettingsWindow.pendingShortcutID = shortcutID
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    private func handle(_ item: LauncherItem) {
        // Command rows are recorded by CommandApplier.apply itself (same id),
        // which also covers hotkey/menu/URL triggers — recording here too
        // would double-count launcher activations.
        if case .command = item {
            // skip
        } else {
            UsageTracker.shared.record(item.id)
        }
        switch item {
        case .command(let command, _):
            close()
            CommandApplier.shared.apply(command, target: target ?? WindowManipulator.frontmostWindow())
        case .appShortcut(let shortcut, _):
            close()
            AppShortcutStore.shared.activate(shortcut.id)
        case .installedApp(let app, _):
            close()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.hides = false
            NSWorkspace.shared.openApplication(at: app.bundleURL, configuration: configuration) { runningApp, error in
                if let error {
                    Task { @MainActor in HUD.show(error.localizedDescription) }
                    return
                }
                runningApp?.activate(options: [.activateAllWindows])
            }
        case .launcherAction(let action):
            if case .clipboardHistory = action {
                viewModel.selectCategory(.clipboard)
                return
            }
            if case .pickColor = action {
                close()
                pickColorFromScreen()
                return
            }
            if case .addSnippet = action {
                openSnippetsSettings()
                return
            }
            if case .addShortcut = action {
                openShortcutsSettings()
                return
            }
            close()
            switch action {
            case .settings:
                openSettingsWindow()
            case .checkForUpdates:
                UpdateChecker.checkForUpdates()
            case .quit:
                NSApp.terminate(nil)
            case .clipboardHistory, .pickColor, .addSnippet, .addShortcut:
                break
            }
        case .clipboardEntry(let item):
            close()
            pasteClipboardItem(item)
        case .colorEntry(let color):
            // Return copies the hex; rgb/hsl live on the row's context menu.
            close()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(color.hex, forType: .string)
            HUD.show("Copied \(color.hex)")
        case .snippetEntry(let snippet):
            close()
            let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
            let resolved = SnippetTemplate.resolve(snippet.content, clipboardContent: clipboard)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(resolved, forType: .string)
            HUD.show("Snippet copied to clipboard")
        case .transformEntry(let transform):
            close()
            applyTransformDirectly(transform)
        case .calculatorResult(_, _, let value):
            close()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(value, forType: .string)
            HUD.show("Copied")
        case .toolEntry(let category, _):
            viewModel.selectCategory(category)
        }
    }

    private func ensurePanel() -> LauncherPanel {
        if let panel { return panel }

        let panel = LauncherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        let hostingView = NSHostingView(
            rootView: LauncherView(viewModel: viewModel) { [weak self] item in
                self?.handle(item)
            }
        )
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = hostingView

        self.panel = panel
        installKeyMonitor()
        observeContentChanges()
        return panel
    }

    private func observeContentChanges() {
        resizeCancellable = viewModel.objectWillChange.sink { [weak self] _ in
            // The options modal is an overlay: it doesn't change the content
            // size, but a short results list still has to grow to the modal's
            // minimum. Re-derive from the last intrinsic measurement (no new
            // measurement — the content itself drives every other resize).
            guard let self else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let report = self.lastIntrinsic {
                    self.setPanelHeight(self.clampContentHeight(report.size.height))
                } else {
                    self.measureAndFit()
                }
            }
        }
    }

    /// The content's ideal size (tagged with the category it was rendered
    /// for). Reports for the outgoing category are ignored: SwiftUI applies a
    /// switch a turn later, and animating to that stale height first is what
    /// made the panel resize twice.
    func contentIntrinsicSizeDidChange(_ report: LauncherIntrinsicSize) {
        guard report.category == viewModel.selectedCategory else { return }
        lastIntrinsic = report
        setPanelHeight(clampContentHeight(report.size.height))
    }

    /// Panel height changes snap, except for large jumps (mode switches, the
    /// expanded chat, the options modal) which ease — running a 0.2s
    /// animation for every result row would make typing feel laggy.
    private func setPanelHeight(_ height: CGFloat) {
        guard let current = viewModel.panelHeight else {
            viewModel.panelHeight = height
            return
        }
        // Never re-assign an unchanged value: `panelHeight` is @Published and
        // the observer below runs on every change, which would spin.
        guard abs(current - height) > 0.5 else { return }
        if abs(current - height) > 60 {
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.panelHeight = height
            }
        } else {
            viewModel.panelHeight = height
        }
    }

    /// The content's laid-out size, reported by `LauncherView` on every change
    /// — including each frame of a SwiftUI size animation.
    ///
    /// The window follows it instead of animating its own frame. One clock
    /// (SwiftUI) animates the material and the content together; the previous
    /// design animated the window with `NSAnimationContext` while SwiftUI
    /// animated the content, so during a category switch the window lagged the
    /// material (clipping its corners/edges) and the shadow trailed both —
    /// which read as a glitchy jump into the sidebar tools.
    func contentSizeDidChange(_ size: CGSize) {
        lastContentSize = size
        // Resizing the window re-lays out the hosting view synchronously; the
        // guard keeps that from re-entering through the same preference.
        guard !applyingContentSize else { return }
        applyingContentSize = true
        defer { applyingContentSize = false }
        applyContentSize(size)
    }

    private func applyContentSize(_ size: CGSize) {
        guard let panel, panel.isVisible else { return }
        guard let target = targetFrame(width: size.width, height: clampContentHeight(size.height)) else { return }
        guard target != lastTargetFrame else { return }
        lastTargetFrame = target
        // `display: true` keeps the material and the window's shadow in step
        // with the frame during an animation; skipping the display pass lets a
        // frame of stale pixels show through at the edges.
        panel.setFrame(target, display: true)
    }

    /// The height the panel may take for the current content: capped for the
    /// list categories (their ScrollView handles overflow), the options modal
    /// needs a minimum so it isn't clipped, and the sidebar tools size to
    /// their content.
    private func clampContentHeight(_ height: CGFloat) -> CGFloat {
        let unbounded = viewModel.chatExpanded
            || viewModel.selectedCategory == .scratchpad
            || viewModel.selectedCategory == .aiChat
        var height = min(height, unbounded ? .greatestFiniteMagnitude : 440)
        height = max(height, 52)
        if viewModel.optionsItemID != nil {
            height = max(height, 320)
        }
        return height
    }

    /// Preflight measurement, used only while the panel is hidden (`show()`,
    /// `prewarm()`): there is no visible content geometry to follow yet, and
    /// opening at the previous session's size would flash the wrong frame.
    private func measureAndFit() {
        guard let panel, let hostingView = panel.contentView as? NSHostingView<LauncherView> else { return }
        let fittingSize = hostingView.fittingSize
        guard let target = targetFrame(
            width: LauncherViewModel.panelWidth(for: viewModel.selectedCategory),
            height: clampContentHeight(fittingSize.height)
        ) else { return }
        lastTargetFrame = target
        panel.setFrame(target, display: true)
    }

    private func targetFrame(width: CGFloat, height: CGFloat) -> NSRect? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return nil }
        let visible = screen.visibleFrame
        let scale = screen.backingScaleFactor
        // Pixel-align size and origin to avoid sub-pixel jitter on non-HiDPI displays.
        let alignedWidth = (width * scale).rounded() / scale
        let alignedHeight = (height * scale).rounded() / scale
        let x = visible.midX - alignedWidth / 2
        // The top edge is fixed for the panel's lifetime: deriving it from the
        // requested height (top = maxY - 32% - height) re-derived it on every
        // frame of a height animation, and any mismatch between the requested
        // and applied height nudged the whole panel — the search box visibly
        // shifted when switching tools.
        let top = panelTop ?? (visible.maxY - visible.height * 0.32)
        // Never target below the visible frame: a panel taller than the 32%
        // slot pushed y negative and AppKit clamped the window to the bottom
        // edge of the screen.
        let y = max(visible.minY, top - alignedHeight)
        let alignedX = (x * scale).rounded() / scale
        let alignedY = (y * scale).rounded() / scale
        return NSRect(x: alignedX, y: alignedY, width: alignedWidth, height: alignedHeight)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isKeyWindow else { return event }

            if event.modifierFlags.contains(.command), event.keyCode == 43 {
                self.close()
                self.openSettingsWindow()
                return nil
            }

            // Options modal (Cmd+K): arrows + Return drive its actions;
            // everything else passes through so the hotkey recorder keeps
            // receiving raw keystrokes.
            if self.viewModel.optionsItemID != nil {
                if event.keyCode == 53 {
                    self.viewModel.optionsItemID = nil
                    return nil
                }
                if event.modifierFlags.contains(.command), event.keyCode == 40 {
                    self.viewModel.optionsItemID = nil
                    return nil
                }
                if event.keyCode == 125 {
                    self.viewModel.moveOptionsSelection(1)
                    return nil
                }
                if event.keyCode == 126 {
                    self.viewModel.moveOptionsSelection(-1)
                    return nil
                }
                if event.keyCode == 36 || event.keyCode == 76 {
                    self.viewModel.activateSelectedOption()
                    return nil
                }
                return event
            }

            if event.modifierFlags.contains(.command) {
                let numberKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
                if let index = numberKeyCodes.firstIndex(of: event.keyCode) {
                    self.viewModel.selectCategoryByIndex(index)
                    return nil
                }
                // Cmd+K — options for the highlighted row, the keyboard
                // equivalent of the right-click context menu.
                if event.keyCode == 40 {
                    self.showOptionsForSelectedItem()
                    return nil
                }
            }

            // AI Chat: typing and Return reach the message field; Cmd+N
            // starts a new discussion. Return sends, Shift+Return inserts a
            // newline — both swallowed before the field (macOS fires
            // onSubmit for Shift+Return too). Esc/Tab are launcher
            // navigation.
            if self.viewModel.selectedCategory == .aiChat {
                if event.modifierFlags.contains(.command), event.keyCode == 45 {
                    self.viewModel.createNewChatDiscussion()
                    return nil
                }
                switch event.keyCode {
                case 53:
                    // Esc stops a running reply first; only then is it launcher
                    // navigation (tool → tools panel → close).
                    if self.viewModel.chatSending {
                        self.viewModel.stopChatResponse()
                    } else {
                        self.handleEscape()
                    }
                    return nil
                case 48:
                    self.handleEscape()
                    return nil
                case 36, 76:
                    if event.modifierFlags.contains(.shift) {
                        self.viewModel.chatInput += "\n"
                    } else {
                        self.viewModel.sendChatMessage()
                    }
                    return nil
                default:
                    return event
                }
            }

            // Text Transformer mode: arrows pick a transformation, Return
            // replaces the selection, everything else is swallowed (there
            // is no text field to receive typing).
            if self.viewModel.selectedCategory == .textTransformer {
                switch event.keyCode {
                case 125:
                    self.viewModel.moveTransformSelection(1)
                    return nil
                case 126:
                    self.viewModel.moveTransformSelection(-1)
                    return nil
                case 36, 76:
                    self.applySelectedTransform()
                    return nil
                case 53:
                    self.handleEscape()
                    return nil
                case 48:
                    self.handleEscape()
                    return nil
                default:
                    return nil
                }
            }

            // Scratchpad: the editor needs Return, arrows, and all text
            // keys; only Esc and Tab are launcher navigation. Cmd+N creates
            // a note. The notes sidebar is click-driven.
            if self.viewModel.selectedCategory == .scratchpad {
                if event.modifierFlags.contains(.command), event.keyCode == 45 {
                    self.viewModel.createNote()
                    return nil
                }
                switch event.keyCode {
                case 53:
                    self.handleEscape()
                    return nil
                case 48:
                    self.handleEscape()
                    return nil
                default:
                    return event
                }
            }

            switch event.keyCode {
            case 48:
                // Tab walks the list like ↓ (Shift+Tab like ↑).
                self.viewModel.moveSelection(event.modifierFlags.contains(.shift) ? -1 : 1)
                return nil
            case 123, 124, 125, 126:
                if event.keyCode == 125 {
                    self.viewModel.moveSelection(1)
                    return nil
                }
                if event.keyCode == 126 {
                    self.viewModel.moveSelection(-1)
                    return nil
                }
                return event
            case 36, 76:
                if let item = self.viewModel.selectedItem() {
                    self.handle(item)
                }
                return nil
            case 53:
                self.handleEscape()
                return nil
            default:
                return event
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func openSettingsWindow() {
        // The observer on the menu-bar label (StatusBarLabel) owns the full
        // open sequence — the .menu-style MenuBarExtra content that used to
        // observe this is only instantiated while the menu is open, so it
        // never fired from here.
        NotificationCenter.default.post(name: .openSettings, object: nil)
    }

    private func pasteClipboardItem(_ item: ClipboardItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        switch item.kind {
        case .text:
            if let text = item.textContent {
                pasteboard.setString(text, forType: .string)
            }
        case .image:
            if let data = item.imageData {
                // Stored images are PNG (TIFF screenshots are transcoded on
                // capture); a legacy entry from an old history is still TIFF.
                pasteboard.setData(data, forType: ClipboardImage.isPNG(data) ? .png : .tiff)
            }
        case .fileURL:
            if let url = item.fileURL {
                pasteboard.writeObjects([url as NSURL])
            }
        }

        let source = CGEventSource(stateID: .hidSystemState)
        let vDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true)
        vDown?.flags = .maskCommand
        let vUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
        vUp?.flags = .maskCommand
        vDown?.post(tap: .cghidEventTap)
        vUp?.post(tap: .cghidEventTap)
    }
}

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
