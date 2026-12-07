import Foundation
import KeyboardShortcuts
import ChumCore
import AppKit
import SwiftUI

enum LauncherAction: String, CaseIterable, Identifiable {
    case settings
    case clipboardHistory
    case pickColor
    case addSnippet
    case addShortcut
    case checkForUpdates
    case quit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .settings: return "Settings"
        case .clipboardHistory: return "Clipboard History"
        case .pickColor: return "Pick Color from Screen"
        case .addSnippet: return "Add New Snippet"
        case .addShortcut: return "Add New Shortcut"
        case .checkForUpdates: return "Check for Updates"
        case .quit: return "Quit Chum"
        }
    }

    var icon: String {
        switch self {
        case .settings: return "gearshape"
        case .clipboardHistory: return "clipboard"
        case .pickColor: return "eyedropper"
        case .addSnippet: return "plus.square.on.square"
        case .addShortcut: return "plus.circle"
        case .checkForUpdates: return "arrow.clockwise.circle"
        case .quit: return "power"
        }
    }

}

enum LauncherIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100
        return cache
    }()

    /// Saved-color swatches, cached by hex so rows don't re-render their
    /// drawing handler on every pass.
    static func colorSwatch(for color: SavedColor) -> NSImage? {
        let key = "swatch.\(color.hex)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            ColorStore.nsColor(for: color.hex).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 5, yRadius: 5).fill()
            // A faint border so white swatches survive light backgrounds.
            NSColor.controlTextColor.withAlphaComponent(0.15).setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 5, yRadius: 5)
            border.lineWidth = 1
            border.stroke()
            return true
        }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Decoded clipboard thumbnails, cached by entry id so image rows don't
    /// re-decode their data on every render.
    static func clipboardImage(for item: ClipboardItem) -> NSImage? {
        guard item.kind == .image, let data = item.imageData else { return nil }
        let key = item.id.uuidString as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = NSImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

enum LauncherItem: Identifiable {
    case command(WindowCommand, hotkeyName: KeyboardShortcuts.Name)
    case appShortcut(AppShortcut, hotkeyName: KeyboardShortcuts.Name)
    case installedApp(AppChooserItem, hotkeyName: KeyboardShortcuts.Name)
    case launcherAction(LauncherAction)
    case clipboardEntry(ClipboardItem)
    case snippetEntry(Snippet)
    case colorEntry(SavedColor)
    case toolEntry(LauncherViewModel.Category, number: Int)
    case transformEntry(TextTransform)
    case calculatorResult(title: String, subtitle: String, valueToCopy: String)
    /// Raycast-style "Ask AI": sends the typed query to the model and streams
    /// the answer in the launcher itself. It is a suggestion row, never stored.
    case quickAI(prompt: String)

    var id: String {
        switch self {
        case .command(_, let name), .appShortcut(_, let name), .installedApp(_, let name):
            return name.rawValue
        case .launcherAction(let action):
            return "launcherAction.\(action.rawValue)"
        case .clipboardEntry(let item):
            return "clipboard.\(item.id.uuidString)"
        case .snippetEntry(let snippet):
            return "snippet.\(snippet.id.uuidString)"
        case .colorEntry(let color):
            return "color.\(color.id.uuidString)"
        case .toolEntry(let category, _):
            return "tool.\(category.rawValue)"
        case .transformEntry(let transform):
            return "transform.\(transform.rawValue)"
        case .calculatorResult:
            return "calculator"
        case .quickAI:
            return "quickAI"
        }
    }

    var title: String {
        switch self {
        case .command(let command, _):
            return command.name
        case .appShortcut(let shortcut, _):
            return shortcut.name
        case .installedApp(let app, _):
            return app.name
        case .launcherAction(let action):
            return action.title
        case .clipboardEntry(let item):
            return item.displayName
        case .snippetEntry(let snippet):
            return snippet.name
        case .colorEntry(let color):
            return color.hex
        case .toolEntry(let category, _):
            return category.label
        case .transformEntry(let transform):
            return transform.name
        case .calculatorResult(let title, _, _):
            return title
        case .quickAI:
            return "Ask AI"
        }
    }

    var hotkeyName: KeyboardShortcuts.Name? {
        switch self {
        case .command(_, let name), .appShortcut(_, let name), .installedApp(_, let name):
            return name
        case .launcherAction, .clipboardEntry, .snippetEntry, .colorEntry, .toolEntry, .transformEntry, .calculatorResult, .quickAI:
            return nil
        }
    }

    var icon: String {
        switch self {
        case .command:
            return "macwindow"
        case .appShortcut(let shortcut, _):
            switch shortcut.kind {
            case .app: return "arrow.right.square"
            case .url: return "link"
            case .folder: return "folder"
            }
        case .installedApp:
            return "app"
        case .launcherAction(let action):
            return action.icon
        case .clipboardEntry(let item):
            switch item.kind {
            case .text: return "text.alignleft"
            case .image: return "photo"
            case .fileURL: return "doc"
            }
        case .snippetEntry:
            return "text.append"
        case .colorEntry:
            return "eyedropper"
        case .toolEntry(let category, _):
            return category.icon
        case .transformEntry:
            return "textformat"
        case .calculatorResult:
            return "plus.forwardslash.minus"
        case .quickAI:
            return "sparkles"
        }
    }

    var iconImage: NSImage? {
        switch self {
        case .installedApp(let app, _):
            return app.icon
        case .clipboardEntry(let item):
            return LauncherIconCache.clipboardImage(for: item)
        case .colorEntry(let color):
            return LauncherIconCache.colorSwatch(for: color)
        case .command, .appShortcut, .launcherAction, .snippetEntry, .toolEntry, .transformEntry, .calculatorResult, .quickAI:
            return nil
        }
    }

    var searchText: String {
        switch self {
        case .clipboardEntry(let item):
            return "\(title)\n\(item.preview)"
        default:
            return subtitle.map { "\(title)\n\($0)" } ?? title
        }
    }

    var section: String {
        switch self {
        case .command(_, let name):
            return name.rawValue.hasPrefix("action.") ? "Actions" : "Window Commands"
        case .appShortcut:
            return "Shortcuts"
        case .installedApp:
            return "Applications"
        case .launcherAction:
            return "Chum"
        case .clipboardEntry:
            return "Clipboard"
        case .snippetEntry:
            return "Snippets"
        case .colorEntry:
            return "Colors"
        case .toolEntry:
            return "Tools"
        case .transformEntry:
            return "Text Transforms"
        case .calculatorResult:
            return "Calculator"
        case .quickAI:
            return "Chum"
        }
    }

    var subtitle: String? {
        switch self {
        case .clipboardEntry(let item):
            switch item.kind {
            case .text:
                let preview = item.preview
                return preview.count > 60 ? String(preview.prefix(60)) + "..." : preview
            case .fileURL:
                return item.fileURL?.path
            case .image:
                return nil
            }
        case .snippetEntry(let snippet):
            return snippet.keyword
        case .colorEntry(let color):
            return color.rgbText
        case .transformEntry:
            return "Transform the selected text"
        case .calculatorResult(_, let subtitle, _):
            return subtitle
        case .quickAI(let prompt):
            return "Prompt: \(prompt) · ⌘↵"
        default:
            return nil
        }
    }
}

struct LauncherSection: Identifiable {
    let title: String
    let items: [LauncherItem]
    var id: String { title }
}

final class LauncherViewModel: ObservableObject {

    /// A launch candidate with everything the search path needs resolved once
    /// when the item list is built, instead of on every keystroke.
    private struct SearchEntry {
        let item: LauncherItem
        let section: String
        let hotkeyDisplay: String?
    }
    enum Category: String, CaseIterable, Hashable {
        case all
        case commands
        case shortcuts
        case applications
        case clipboard
        case snippets
        case scratchpad
        case chum
        case textTransformer
        case aiChat
        case colorPicker

        var label: String {
            switch self {
            case .all: return "All"
            case .commands: return "Window Commands"
            case .shortcuts: return "Shortcuts"
            case .applications: return "Apps"
            case .clipboard: return "Clipboard"
            case .snippets: return "Snippets"
            case .scratchpad: return "Scratchpad"
            case .chum: return "Chum"
            case .textTransformer: return "Text Transformer"
            case .aiChat: return "AI Chat"
            case .colorPicker: return "Color Picker"
            }
        }

        var icon: String {
            switch self {
            case .all: return "magnifyingglass"
            case .commands: return "macwindow"
            case .shortcuts: return "arrow.right.square"
            case .applications: return "app"
            case .clipboard: return "clipboard"
            case .snippets: return "text.append"
            case .scratchpad: return "square.and.pencil"
            case .chum: return "gearshape"
            case .textTransformer: return "textformat"
            case .aiChat: return "sparkles"
            case .colorPicker: return "eyedropper"
            }
        }

        /// The tools listed in the tools panel (the launcher's home view) and
        /// addressed by Cmd+1..n. Apps is the first entry; the rest follow
        /// the settings tab toggles. Shortcuts sits just before Chum so the
        /// existing Cmd numbers keep their muscle memory; Chum is last:
        /// Settings, Check for Updates, and Quit have no other surface now
        /// that the launcher has no cross-section search.
        static var toolCases: [Category] {
            var cases: [Category] = [.applications]
            if AppSettings.launcherClipboardTab { cases.append(.clipboard) }
            cases.append(.colorPicker)
            if AppSettings.launcherSnippetsTab { cases.append(.snippets) }
            cases.append(.scratchpad)
            cases.append(.textTransformer)
            cases.append(.aiChat)
            cases.append(.shortcuts)
            cases.append(.chum)
            return cases
        }
    }

    /// The search field's prompt, per category: the launcher has no
    /// cross-section search, so the field always says what it searches.
    var placeholder: String {
        switch selectedCategory {
        case .all: return "Search tools, apps, and more…"
        case .commands: return "Search window commands…"
        case .shortcuts: return "Search shortcuts…"
        case .applications: return "Search apps…"
        case .clipboard: return "Search clipboard history…"
        case .snippets: return "Search snippets…"
        case .chum: return "Search Chum…"
        case .scratchpad, .textTransformer, .aiChat, .colorPicker: return ""
        }
    }

    /// One-line empty state for a list with nothing in it and no query. A
    /// non-empty query has its own “No results for …” line in the view.
    var emptyStateMessage: String? {
        guard filtered.isEmpty,
              query.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        switch selectedCategory {
        case .clipboard:
            return "No clipboard items yet \u{2014} copy something and it shows up here."
        case .commands:
            return "No window commands yet \u{2014} add or restore the defaults in Settings."
        case .applications:
            return "No apps found \u{2014} Chum scans /Applications and ~/Applications."
        case .snippets:
            return "No snippets yet \u{2014} add one in Settings \u{2192} Snippets."
        case .shortcuts:
            return "No shortcuts yet \u{2014} add one in Settings \u{2192} Shortcuts."
        case .colorPicker:
            return "No saved colors yet \u{2014} pick one from the screen."
        case .all, .scratchpad, .textTransformer, .aiChat, .chum:
            return nil
        }
    }

    /// In the Spotlight-style home (Settings → Launcher → On open → Search
    /// bar) the panel starts as a bare field; ↓/Tab reveals the tools panel.
    /// Always true while the tools-panel home is selected.
    @Published var showsToolsPanel = false {
        // The home list is derived from this flag, so revealing/collapsing the
        // panel has to recompute the rows (the controller then resizes).
        didSet { updateResults() }
    }

    var usesSearchBarHome: Bool {
        AppSettings.launcherHomeStyle == .searchBar
    }

    @Published var selectedCategory: Category = .all {
        didSet { selectedIndex = 0; updateResults() }
    }
    @Published var query = "" {
        didSet { selectedIndex = 0; updateResults() }
    }
    @Published var selectedIndex = 0
    @Published var focusToken = UUID()
    /// The hovered result row, tracked here (not per-row @State): rows are
    /// reused across section changes under the same identity, where @State
    /// can survive a missed hover-exit and stay stuck highlighted.
    @Published var hoveredID: String?
    /// The row whose options modal (Cmd+K) is open, and the keyboard
    /// selection within it.
    @Published var optionsItemID: String?
    @Published var optionsSelectedIndex = 0

    /// An activatable row in the options modal (the hotkey recorder is
    /// rendered separately and stays mouse-driven).
    enum OptionsAction: Identifiable {
        case favorite
        case addShortcut
        case removeShortcut
        case editSnippet

        var id: String {
            switch self {
            case .favorite: return "favorite"
            case .addShortcut: return "addShortcut"
            case .removeShortcut: return "removeShortcut"
            case .editSnippet: return "editSnippet"
            }
        }
    }

    /// The row the modal applies to, resolved against the current results
    /// (a stale id closes the modal).
    var optionsItem: LauncherItem? {
        guard let id = optionsItemID else { return nil }
        return filtered.first { $0.id == id }
    }

    var optionsActions: [OptionsAction] {
        guard let item = optionsItem else { return [] }
        var actions: [OptionsAction] = []
        if isFavoritable(item) {
            actions.append(.favorite)
        }
        if case .snippetEntry = item {
            actions.append(.editSnippet)
        }
        if case .installedApp(_, let name) = item, name.rawValue.hasPrefix("installedApp.") {
            actions.append(.addShortcut)
        }
        if underlyingShortcut(for: item) != nil {
            actions.append(.removeShortcut)
        }
        return actions
    }

    func openOptions(for id: String) {
        if optionsItemID == id {
            optionsItemID = nil
        } else {
            optionsItemID = id
            optionsSelectedIndex = 0
        }
    }

    func moveOptionsSelection(_ delta: Int) {
        let count = optionsActions.count
        guard count > 0 else { return }
        optionsSelectedIndex = (optionsSelectedIndex + delta + count) % count
    }

    func activateSelectedOption() {
        guard let action = optionsActions[safe: optionsSelectedIndex],
              let item = optionsItem else { return }
        switch action {
        case .favorite:
            toggleFavorite(item.id)
        case .addShortcut:
            // Create the shortcut (name autofilled) and hand off to Settings
            // on the new shortcut so the hotkey can be recorded there.
            guard case .installedApp(let app, _) = item else { return }
            let added = AppShortcutStore.shared.add(app.appShortcut)
            optionsItemID = nil
            LauncherController.shared.openSettingsRevealingShortcut(added.id)
        case .removeShortcut:
            guard let shortcut = underlyingShortcut(for: item) else { return }
            AppShortcutStore.shared.remove(shortcut)
            LauncherController.shared.refreshItems()
            optionsItemID = nil
        case .editSnippet:
            // Snippets are managed in Settings; this is the modal's handoff.
            optionsItemID = nil
            LauncherController.shared.openSnippetsSettings()
        }
    }

    /// The AppShortcut behind a row, when there is one.
    func underlyingShortcut(for item: LauncherItem) -> AppShortcut? {
        switch item {
        case .appShortcut(let shortcut, _):
            return shortcut
        case .installedApp(let app, let name) where name.rawValue.hasPrefix("appJump."):
            return AppShortcutStore.shared.validShortcuts.first {
                $0.kind == .app
                    && ($0.bundleIdentifier != nil && $0.bundleIdentifier == app.bundleIdentifier
                        || $0.bundleURL?.path == app.bundleURL.path)
            }
        default:
            return nil
        }
    }

    /// The composer draft and send state live here (not view @State) so
    /// the LauncherController key monitor can drive the keyboard: Return
    /// sends, Shift+Return inserts a newline, and the panel-height
    /// LayoutSignature tracks the vertically growing field.
    @Published var chatInput = ""
    @Published var chatSending = false
    @Published var chatError: String?
    /// Quick AI's expand toggle: normal launcher-sized panel vs ~80% of
    /// the viewport for long conversations.
    @Published var chatExpanded = false

    /// The sidebar Archive toggles: notes/chats list vs the archived items.
    @Published var notesSidebarShowsArchive = false
    @Published var chatsSidebarShowsArchive = false

    /// The Text Transformer tool captures the frontmost app's selection on
    /// entry and previews transformations over it.
    enum TransformerState {
        case capturing
        case noSelection
        case ready
    }

    @Published var transformerState: TransformerState = .capturing
    @Published var transformerText: String = ""
    @Published var transformSelectedIndex = 0
    /// The enabled transformations in the user's chosen order
    /// (Settings → Text Transformer), loaded on tool entry.
    @Published var transforms: [TextTransform] = []
    @Published private(set) var filtered: [LauncherItem] = []
    @Published private(set) var sections: [LauncherSection] = []
    /// Mirrors `FavoritesStore` so rows re-render when a favorite toggles.
    @Published private(set) var favorites: Set<String> = FavoritesStore.shared.ids

    @Published var items: [LauncherItem] = [] {
        didSet {
            // Hotkey labels are cheap (only hotkey-carrying rows) and every
            // list needs them; the search index is not — see `ensureIndex`.
            rebuildHotkeyDisplays()
            indexIsDirty = true
            updateResults()
        }
    }

    /// Precomputed search index: item list → search text, lowercased matching
    /// buffer, section, and resolved hotkey label, all computed once per
    /// item-list rebuild instead of per keystroke.
    ///
    /// Built lazily on first use: the launcher opens on the tools panel,
    /// which lists tool rows (and, while the query is empty, reads no index
    /// at all), so an open never pays for ~500 rows of search text.
    private var index: [FuzzyMatch.Indexed<SearchEntry>] = []
    private var indexIsDirty = true

    private func ensureIndex() {
        guard indexIsDirty else { return }
        indexIsDirty = false
        index = items.map { item in
            let entry = SearchEntry(
                item: item,
                section: item.section,
                hotkeyDisplay: item.hotkeyName.flatMap { hotkeyDisplays[$0.rawValue] }
            )
            return FuzzyMatch.Indexed(item: entry, text: searchTextWithAlias(item))
        }
    }

    /// Hotkey display strings keyed by `KeyboardShortcuts.Name.rawValue`.
    private var hotkeyDisplays: [String: String] = [:]

    func hotkeyDisplay(for item: LauncherItem) -> String? {
        guard let name = item.hotkeyName else { return nil }
        return hotkeyDisplays[name.rawValue]
    }

    /// The global hotkey recorded for a tool, rendered on its tools-panel row
    /// next to the ⌘-number badge. Read live rather than cached: the panel is
    /// rebuilt on open, and the recorder shows the current value either way.
    func toolHotkeyDisplay(for category: Category) -> String? {
        guard let name = HotkeyManager.toolHotkeyName(for: category) else { return nil }
        return KeyboardShortcuts.getShortcut(for: name)?.hyperDescription
    }

    private func rebuildHotkeyDisplays() {
        hotkeyDisplays.removeAll()
        // Register hotkey labels for every row the launcher can show. The
        // on-demand shortcut rows (see `shortcutItems`) are not in `items` —
        // an `.app` shortcut rides the Applications row instead — and a
        // shortcut whose app is no longer scanned has no Applications row at
        // all, so registering them here keeps the Shortcuts tool's hotkey
        // column a plain dict read.
        for item in items + shortcutItems() {
            guard let name = item.hotkeyName,
                  let display = KeyboardShortcuts.getShortcut(for: name)?.hyperDescription
            else { continue }
            hotkeyDisplays[name.rawValue] = display
        }
    }

    /// Every configured shortcut as a launcher row, hotkey name included.
    ///
    /// Built on demand rather than read from `index`: `makeItems` folds
    /// `.app` shortcuts into the Applications rows (so one app doesn't show
    /// twice there), which means app shortcuts have no `.appShortcut` entry
    /// in the index. Both representations share the same `KeyboardShortcuts`
    /// name — hence the same item id — so favourites and usage memory carry
    /// across them; they never appear in the same list, so the shared id
    /// never collides on screen.
    private func shortcutItems() -> [LauncherItem] {
        AppShortcutStore.shared.validShortcuts.map { shortcut in
            .appShortcut(shortcut, hotkeyName: HotkeyManager.appJumpName(for: shortcut.id))
        }
    }

    /// Indexed entries for a list that isn't `items` — the shortcut rows.
    private func indexedEntries(for items: [LauncherItem]) -> [FuzzyMatch.Indexed<SearchEntry>] {
        items.map { item in
            let entry = SearchEntry(
                item: item,
                section: item.section,
                hotkeyDisplay: item.hotkeyName.flatMap { hotkeyDisplays[$0.rawValue] }
            )
            return FuzzyMatch.Indexed(item: entry, text: searchTextWithAlias(item))
        }
    }

    /// The item's search text plus its user alias, so partial alias matches
    /// find the item through normal fuzzy ranking too.
    private func searchTextWithAlias(_ item: LauncherItem) -> String {
        let alias = AliasesStore.shared.alias(for: item.id)
        guard !alias.isEmpty else { return item.searchText }
        return item.searchText + "\n" + alias
    }

    func reset() {
        showsToolsPanel = false
        selectedCategory = .all
        optionsItemID = nil
        query = ""
        selectedIndex = 0
        focusToken = UUID()
        favorites = FavoritesStore.shared.ids
    }

    // MARK: - Scratchpad notes

    /// Cmd+N / the New button: a fresh empty note, opened in the editor.
    func createNote() {
        NotesStore.shared.createNote()
        focusToken = UUID()
    }

    /// Opens a note from the sidebar in the editor.
    func openNote(_ id: UUID) {
        NotesStore.shared.open(id: id)
        focusToken = UUID()
    }

    /// Sidebar context-menu actions.
    func archiveNote(_ id: UUID) {
        NotesStore.shared.archive(id: id)
    }

    func unarchiveNote(_ id: UUID) {
        NotesStore.shared.unarchive(id: id)
    }

    func deleteNote(_ id: UUID) {
        NotesStore.shared.delete(id: id)
    }

    // MARK: - AI Chat

    func createNewChatDiscussion() {
        ChatStore.shared.newDiscussion()
        focusToken = UUID()
    }

    func openSelectedDiscussionID(_ id: UUID) {
        ChatStore.shared.open(id: id)
        focusToken = UUID()
    }

    /// Sidebar context-menu actions.
    func archiveDiscussion(_ id: UUID) {
        ChatStore.shared.archive(id: id)
    }

    func unarchiveDiscussion(_ id: UUID) {
        ChatStore.shared.unarchive(id: id)
    }

    func deleteDiscussionByID(_ id: UUID) {
        ChatStore.shared.delete(id: id)
    }

    /// Sends the composer draft. Keyboard dispatch lives in the
    /// LauncherController key monitor (Return sends, Shift+Return inserts
    /// a newline); the send button calls this directly.
    /// The message currently being streamed into (rendered plain, with a
    /// caret, until the stream ends and markdown takes over).
    @Published private(set) var streamingMessageID: UUID?
    /// The model the composer chip shows; mirrors `ChatService.displayModel`.
    @Published var chatModel = ChatService.displayModel
    private var chatTask: Task<Void, Never>?

    func sendChatMessage() {
        let text = chatInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !chatSending else { return }
        chatError = nil
        chatInput = ""
        ChatStore.shared.appendToCurrent(ChatMessage(role: .user, text: text))
        // Capture the conversation now: the stream may outlive a switch to
        // another discussion (or a ⌘N), and its text belongs here.
        guard let discussionID = ChatStore.shared.currentDiscussion?.id else { return }
        let messages = ChatStore.shared.currentMessages
        let placeholder = ChatMessage(role: .assistant, text: "")
        ChatStore.shared.appendToCurrent(placeholder)

        chatSending = true
        streamingMessageID = placeholder.id
        chatTask?.cancel()
        chatTask = Task { @MainActor in
            do {
                for try await delta in ChatService.stream(messages: messages) {
                    ChatStore.shared.appendText(delta, to: placeholder.id, in: discussionID)
                }
            } catch is CancellationError {
                // Stopped by the user; keep whatever arrived.
            } catch {
                chatError = error.localizedDescription
            }
            ChatStore.shared.finishMessage(placeholder.id, in: discussionID)
            streamingMessageID = nil
            chatSending = false
        }
    }

    /// The composer's stop button: cancels the request, keeping the partial
    /// answer (or dropping the placeholder when nothing arrived).
    func stopChatResponse() {
        chatTask?.cancel()
    }

    func refreshChatModel() {
        chatModel = ChatService.displayModel
    }

    func setChatModel(_ model: String) {
        AppSettings.setAIModel(model)
        chatModel = ChatService.displayModel
        // The chip is a menu: picking from it takes focus off the composer,
        // so hand the caret back instead of making the user click the field.
        focusToken = UUID()
    }

    // MARK: - Quick AI

    /// Inline "Ask AI" state: the launcher shows the question and streams the
    /// answer in place (Raycast's Quick AI). No discussion is created — "Open
    /// in Chat" promotes it into one.
    struct QuickAIState {
        var question: String
        var answer: String = ""
        var isStreaming = true
        var error: String?
    }

    @Published var quickAI: QuickAIState?
    private var quickAITask: Task<Void, Never>?

    func askAI(_ prompt: String) {
        let question = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        quickAITask?.cancel()
        quickAI = QuickAIState(question: question)
        chatError = nil
        let messages = [ChatMessage(role: .user, text: question)]
        quickAITask = Task { @MainActor in
            do {
                for try await delta in ChatService.stream(messages: messages) {
                    guard quickAI != nil else { break }
                    quickAI?.answer += delta
                }
                quickAI?.isStreaming = false
            } catch is CancellationError {
                quickAI?.isStreaming = false
            } catch {
                quickAI?.error = error.localizedDescription
                quickAI?.isStreaming = false
            }
        }
    }

    func dismissQuickAI() {
        quickAITask?.cancel()
        quickAITask = nil
        quickAI = nil
    }

    /// Return in Quick AI: copies the answer. False when there is nothing yet.
    @discardableResult
    func copyQuickAIAnswer() -> Bool {
        guard let answer = quickAI?.answer, !answer.isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(answer, forType: .string)
        return true
    }

    /// ⌘Return in Quick AI: keeps the exchange as a real discussion.
    func openQuickAIInChat() {
        guard let quick = quickAI else { return }
        quickAITask?.cancel()
        quickAITask = nil
        ChatStore.shared.newDiscussion()
        ChatStore.shared.appendToCurrent(ChatMessage(role: .user, text: quick.question))
        if !quick.answer.isEmpty {
            ChatStore.shared.appendToCurrent(ChatMessage(role: .assistant, text: quick.answer))
        }
        quickAI = nil
        selectCategory(.aiChat)
    }

    // MARK: - Text Transformer

    /// Entering the tool clears state and starts capturing the frontmost
    /// app's selection (orchestrated by `LauncherController`, which owns the
    /// panel — the pasteboard fallback needs it hidden).
    func beginTextTransformerCapture() {
        transformerState = .capturing
        transformerText = ""
        transformSelectedIndex = 0
        transforms = AppSettings.orderedTransforms
    }

    func finishTextTransformerCapture(_ text: String?) {
        guard selectedCategory == .textTransformer else { return }
        if let text, !text.isEmpty {
            transformerText = text
            transformerState = .ready
        } else {
            transformerState = .noSelection
        }
    }

    func moveTransformSelection(_ delta: Int) {
        let count = transforms.count
        guard count > 0 else { return }
        transformSelectedIndex = (transformSelectedIndex + delta + count) % count
    }

    func selectedTransform() -> TextTransform? {
        guard transformerState == .ready else { return nil }
        return transforms[safe: transformSelectedIndex]
    }

    func isFavoritable(_ item: LauncherItem) -> Bool {
        switch item {
        case .calculatorResult, .clipboardEntry, .colorEntry, .toolEntry, .transformEntry, .quickAI:
            return false
        default:
            return true
        }
    }

    func isFavorite(_ item: LauncherItem) -> Bool {
        guard isFavoritable(item) else { return false }
        return favorites.contains(item.id)
    }

    func toggleFavorite(_ id: String) {
        FavoritesStore.shared.toggle(id)
        favorites = FavoritesStore.shared.ids
        updateResults()
    }

    /// Recomputes `filtered` and `sections` exactly once per input change.
    /// These are read repeatedly by the view body (once per row), so they are
    /// stored instead of computed. `filtered` is always the sections flattened
    /// in display order — the selection walks what's on screen, so no
    /// visible row can be skipped or visited out of order.
    private func updateResults() {
        hoveredID = nil
        let trimmed = query.trimmingCharacters(in: .whitespaces)

        // The tools panel is the launcher's home: it lists the tools, and
        // typing filters that list. There is no cross-section search — every
        // other category searches its own contents only.
        if selectedCategory == .all {
            if trimmed.isEmpty {
                // Spotlight-style home: nothing but the search bar until the
                // user types (or asks for the tools panel with ↓/Tab).
                if usesSearchBarHome, !showsToolsPanel {
                    sections = []
                    filtered = []
                    return
                }
                // The home list proper: the tool rows, in `toolCases` order.
                sections = Self.makeSections(from: Self.toolEntries())
                filtered = sections.flatMap { $0.items }
                return
            }

            var ranked = toolsPanelMatches(trimmed)
            // Calculations (math, units, currency) live here because the
            // tools panel is the only free-text surface that isn't scoped to
            // a category. Parsing is O(query length); the rates autoclosure
            // only evaluates when the query looks like a currency conversion.
            if let calc = Calculator.parse(
                query: trimmed,
                rates: ExchangeRateStore.shared.currentRates(),
                baseCurrency: AppSettings.baseCurrency,
                preferredUnits: AppSettings.preferredUnits
            ) {
                ranked.insert(.calculatorResult(
                    title: calc.display,
                    subtitle: calc.subtitle,
                    valueToCopy: calc.clipboardValue
                ), at: 0)
            }
            // Raycast-style "Ask AI": a suggestion at the end of the list (and
            // the only row when nothing matches). ⌘↵ sends the query too.
            ranked.append(.quickAI(prompt: trimmed))
            // One flat section, so the score order survives. `makeSections`
            // would re-group by `sectionOrder`, whose "Tools" entry outranks
            // "Applications" — that would put every tool row back above every
            // app and undo the ranking that just lifted the best-matching app
            // to the top. A single section also means no headers, which is
            // what a mixed result list wants.
            sections = ranked.isEmpty ? [] : [LauncherSection(title: "Results", items: ranked)]
            filtered = ranked
            return
        }

        if trimmed.isEmpty {
            let recent = recentItems(for: selectedCategory)
            sections = Self.makeSections(from: recent, order: Self.sectionOrder(for: selectedCategory))
            filtered = sections.flatMap { $0.items }
            return
        }

        // Scope to the category before ranking so an Apps search doesn't
        // fuzzy-score commands, snippets, and clipboard items. Each fuzzy
        // score gets a bounded usage bonus, so the items you actually use
        // most (usage memory) rise above near-equal fuzzy matches.
        //
        // Shortcuts are the exception: their rows are laid out on demand
        // (see `shortcutItems`), so they are indexed here instead of being
        // read out of `index`.
        ensureIndex()
        let scoped = selectedCategory == .shortcuts
            ? indexedEntries(for: shortcutItems())
            : index.filter { includesInCategory($0.item) }
        var ranked: [LauncherItem] = FuzzyMatch.rankedIndexed(scoped, query: query) { entry in
            UsageTracker.shared.rankBonus(for: entry.item.id)
        }.map { $0.item.item }

        // An exact alias match beats every fuzzy interpretation: "sys" with
        // an alias "sys" ranks the aliased item first, above System
        // Information.
        let lowered = trimmed.lowercased()
        let aliasMatches = AliasesStore.shared.aliases
        if !aliasMatches.isEmpty {
            let exact = ranked.filter { aliasMatches[$0.id]?.lowercased() == lowered }
            if !exact.isEmpty {
                ranked = exact + ranked.filter { aliasMatches[$0.id]?.lowercased() != lowered }
            }
        }

        sections = Self.makeSections(from: ranked)
        filtered = sections.flatMap { $0.items }
    }

    /// The tools panel's searchable rows: tool rows, the enabled text
    /// transforms, the configured shortcuts and every installed app, ranked
    /// in ONE score sort with the same usage bonus the per-category search
    /// applies.
    ///
    /// Only the tool rows are tools, but the tools panel is the only unscoped
    /// free-text surface, so it is where typing an app's name has to work —
    /// and it has to work *first*. The fuzzy score already gets that right:
    /// "trans" scores Transmit 30 and Text Transformer 26 (the app matches
    /// contiguously from index 0, the tool matches only the tail of
    /// "text transformer"), so nothing here needs a type priority. What the
    /// old row order did instead was bury the app behind the tool regardless
    /// of score, and re-grouping the ranked list by `sectionOrder` would put
    /// it straight back.
    private func toolsPanelMatches(_ query: String) -> [LauncherItem] {
        // Apps come from the precomputed index, so they cost no string work
        // per keystroke — and they arrive with their aliases already folded
        // into the search text.
        ensureIndex()
        let appEntries = index.filter { $0.item.section == "Applications" }
        let appIDs = Set(appEntries.map { $0.item.item.id })
        // An `.app` shortcut shares its `appjump.<uuid>` id with the matching
        // Applications row (see `shortcutItems`); keep the Applications row,
        // which carries the app icon. Shortcuts to an app the scanner no
        // longer lists have no Applications row, so they stay.
        let homeRows: [LauncherItem] =
            Self.toolEntries() + shortcutItems().filter { !appIDs.contains($0.id) }

        // Transforms match on their NAME only: their row subtitle is
        // "Transform the selected text", and searching that too would make a
        // query like "text" match every one of them.
        let transformEntries = AppSettings.orderedTransforms.map { transform -> FuzzyMatch.Indexed<SearchEntry> in
            let item = LauncherItem.transformEntry(transform)
            return FuzzyMatch.Indexed(
                item: SearchEntry(item: item, section: item.section, hotkeyDisplay: nil),
                text: transform.name
            )
        }

        let candidates = indexedEntries(for: homeRows) + transformEntries + appEntries
        return FuzzyMatch.rankedIndexed(candidates, query: query) { entry in
            UsageTracker.shared.rankBonus(for: entry.item.id)
        }.map { $0.item.item }
    }

    private func includesInCategory(_ entry: SearchEntry) -> Bool {
        switch selectedCategory {
        case .all:
            // Unreachable: the tools panel never searches `index` — it
            // filters its own tool rows.
            return false
        case .commands:
            return entry.section == "Window Commands" || entry.section == "Actions"
        case .shortcuts:
            // Unreachable via search: the Shortcuts tool scopes over
            // `shortcutItems()` (its rows aren't in `index`). The mapping
            // stays so the section is self-describing.
            return entry.section == "Shortcuts"
        case .applications:
            return entry.section == "Applications"
        case .clipboard:
            return entry.section == "Clipboard"
        case .snippets:
            return entry.section == "Snippets"
        case .scratchpad:
            return false
        case .chum:
            guard case .launcherAction(let action) = entry.item else { return false }
            return Self.chumActions.contains(action)
        case .textTransformer, .aiChat:
            return false
        case .colorPicker:
            return entry.section == "Colors"
        }
    }

    private static let sectionOrder = ["Calculator", "Tools", "Window Commands", "Actions", "Text Transforms", "Shortcuts", "Applications", "Clipboard", "Snippets", "Colors", "Chum"]

    /// The Color Picker leads with its "Pick Color from Screen" row, so the
    /// Chum section — where that action lives everywhere else — is hoisted
    /// above the saved "Colors" rows. Its search results are Colors-only, so
    /// the hoist never reorders anything but the empty-query list.
    private static func sectionOrder(for category: Category) -> [String] {
        guard category == .colorPicker else { return sectionOrder }
        return ["Chum"] + sectionOrder.filter { $0 != "Chum" }
    }

    private static func makeSections(from items: [LauncherItem]) -> [LauncherSection] {
        makeSections(from: items, order: sectionOrder)
    }

    private static func makeSections(from items: [LauncherItem], order: [String]) -> [LauncherSection] {
        order.compactMap { title in
            let sectionItems = items.filter { $0.section == title }
            return sectionItems.isEmpty ? nil : LauncherSection(title: title, items: sectionItems)
        }
    }

    /// The tools panel's rows: every tool as a compact row, ⌘-numbered in
    /// `Category.toolCases` order.
    private static func toolEntries() -> [LauncherItem] {
        Category.toolCases.enumerated().map { index, category in
            LauncherItem.toolEntry(category, number: index + 1)
        }
    }

    /// Most-used-first (decayed frequency score), alphabetical for items
    /// with no recorded usage — the empty-query category lists.
    private func sortedByUsage(_ items: [LauncherItem]) -> [LauncherItem] {
        let ids = items.map(\.id)
        let scoredIDs = UsageTracker.shared.sortedByScore(ids)
        let idOrder = Dictionary(uniqueKeysWithValues: scoredIDs.enumerated().map { ($1, $0) })
        return items.sorted { a, b in
            let ia = idOrder[a.id] ?? Int.max
            let ib = idOrder[b.id] ?? Int.max
            if ia != ib { return ia < ib }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    private func recentItems(for category: Category) -> [LauncherItem] {
        switch category {
        case .clipboard:
            return ClipboardStore.shared.items.map { .clipboardEntry($0) }
        case .snippets:
            // The add action leads the list; snippets follow.
            return [.launcherAction(.addSnippet)]
                + SnippetStore.shared.validSnippets.map { .snippetEntry($0) }
        case .colorPicker:
            // The pick action leads the list (its "Chum" section is hoisted
            // above "Colors" for this category); saved colors follow, newest
            // first (the store keeps that order).
            return [.launcherAction(.pickColor)]
                + ColorStore.shared.colors.map { .colorEntry($0) }
        case .shortcuts:
            // Every configured shortcut is listed — with or without a hotkey
            // — so this doubles as the "what have I got?" overview that
            // otherwise only exists in Settings. Rows are most-used first;
            // the add row is a `LauncherAction`, so it sits in the "Chum"
            // section and renders after them (headers are hidden outside the
            // tools panel, so it reads as a trailing action).
            return [.launcherAction(.addShortcut)]
                + sortedByUsage(shortcutItems())
        case .chum:
            // App-level actions only. "Pick Color from Screen", "Add New
            // Snippet", and "Add New Shortcut" live in their own tools (as the
            // leading row there), so repeating them here was just noise.
            return Self.chumActions.map { .launcherAction($0) }
        default:
            break
        }

        ensureIndex()
        let categoryItems = index.filter { includesInCategory($0.item) }.map(\.item.item)
        return sortedByUsage(categoryItems)
    }

    /// The app-level actions the Chum tool lists: the ones with no tool of
    /// their own. The color picker, snippet, and shortcut "add" actions are the
    /// leading rows of their tools and are deliberately absent here.
    private static let chumActions: [LauncherAction] = [.settings, .clipboardHistory, .checkForUpdates, .quit]

    /// Cmd+1..n: open the tool at that position in `toolCases` — the same
    /// numbers the tools panel badges its rows with.
    func selectCategoryByIndex(_ index: Int) {
        let cases = Category.toolCases
        guard index >= 0, index < cases.count else { return }
        selectCategory(cases[index])
    }

    /// The panel/content width per category: the two sidebar tools get a
    /// wider panel so the sidebar doesn't squeeze the editor/conversation.
    /// Single source of truth — the controller sizes the NSPanel with it and
    /// the view frames its content with it.
    static func panelWidth(for category: Category) -> CGFloat {
        switch category {
        // The sidebar tools widen for their 240pt sidebar and roomier text;
        // the search panel keeps its compact Spotlight-ish width.
        case .scratchpad, .aiChat: return 940
        default: return 640
        }
    }

    func selectCategory(_ category: Category) {
        selectedCategory = category
        selectedIndex = 0
        query = ""
        focusToken = UUID()
        if category == .aiChat {
            chatExpanded = false
            chatsSidebarShowsArchive = false
        }
        if category == .scratchpad {
            notesSidebarShowsArchive = false
        }
        if category == .textTransformer {
            LauncherController.shared.enterTextTransformer()
        }
    }

    func setHovered(_ id: String, hovering: Bool) {
        if hovering {
            hoveredID = id
        } else if hoveredID == id {
            hoveredID = nil
        }
    }

    func moveSelection(_ delta: Int) {
        let count = filtered.count
        guard count > 0 else {
            // ↓/Tab on the bare search bar reveals the tools panel.
            if delta > 0 { revealToolsPanel() }
            return
        }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    /// Reveals the tools panel from the Spotlight-style bare search bar.
    func revealToolsPanel() {
        guard selectedCategory == .all,
              query.trimmingCharacters(in: .whitespaces).isEmpty,
              !showsToolsPanel else { return }
        showsToolsPanel = true
    }

    /// Esc in the Spotlight-style home collapses the tools panel back to the
    /// bare field before anything else; returns false when there is nothing to
    /// collapse.
    func collapseToolsPanelOnEscape() -> Bool {
        guard usesSearchBarHome, showsToolsPanel else { return false }
        showsToolsPanel = false
        return true
    }

    func selectedItem() -> LauncherItem? {
        filtered[safe: selectedIndex]
    }
}
