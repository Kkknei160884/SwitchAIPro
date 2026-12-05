import AppKit
import Foundation
import SQLite3

struct AntigravityShortcut: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let url: URL
}

struct AntigravityBrainItem: Identifiable, Equatable {
    let id: String // conversation_id
    let title: String
    let isRunning: Bool
    let folderURL: URL
    let matchedProjectName: String?
    let matchedProjectURL: URL?
    let modifiedDate: Date
    let artifactCount: Int
}

struct AntigravityProjectGroup: Identifiable, Equatable {
    let id: String
    let projectName: String
    let projectURL: URL
    let conversations: [AntigravityBrainItem]
    let latestDate: Date

    var hasRunningConversation: Bool {
        conversations.contains { $0.isRunning }
    }
}

@MainActor
final class AntigravityFinderService: ObservableObject {
    @Published var searchOrPathQuery: String = ""
    @Published private(set) var clipboardDetectedURL: URL? = nil
    @Published private(set) var shortcuts: [AntigravityShortcut] = []
    @Published private(set) var projectGroups: [AntigravityProjectGroup] = []
    @Published private(set) var standaloneConversations: [AntigravityBrainItem] = []
    @Published private(set) var feedbackToast: String? = nil
    @Published private(set) var finderShowsHiddenFiles: Bool = false

    private var lastPasteboardChangeCount: Int = -1
    private let homeDir = FileManager.default.homeDirectoryForCurrentUser

    init() {
        reloadAll()
    }

    func reloadAll() {
        buildShortcuts()
        checkClipboardForPath()
        loadProjectsAndMatchedConversations()
        refreshFinderHiddenFilesFlag()
    }

    /// True when the query looks like a file path / URI / UUID rather than a text filter
    var queryLooksLikePath: Bool {
        let q = searchOrPathQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        if q.hasPrefix("/") || q.hasPrefix("~") || q.hasPrefix(".gemini") ||
           q.lowercased().hasPrefix("file://") || q.contains("](") ||
           q.hasPrefix("scratch/") || q.hasPrefix("brain/") || UUID(uuidString: q) != nil {
            return true
        }
        return false
    }

    var resolvedCustomURL: URL? {
        guard queryLooksLikePath, let url = resolveInputToURL(searchOrPathQuery) else { return nil }
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let parent = url.deletingLastPathComponent()
        if parent.path != "/" && FileManager.default.fileExists(atPath: parent.path) {
            return parent
        }
        return nil
    }

    var filteredProjectGroups: [AntigravityProjectGroup] {
        let q = searchOrPathQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty && !queryLooksLikePath else { return projectGroups }
        return projectGroups.compactMap { group in
            if group.projectName.localizedCaseInsensitiveContains(q) {
                return group
            }
            let matchedConvs = group.conversations.filter { $0.title.localizedCaseInsensitiveContains(q) }
            if !matchedConvs.isEmpty {
                return AntigravityProjectGroup(
                    id: group.id,
                    projectName: group.projectName,
                    projectURL: group.projectURL,
                    conversations: matchedConvs,
                    latestDate: group.latestDate
                )
            }
            return nil
        }
    }

    var filteredStandaloneConversations: [AntigravityBrainItem] {
        let q = searchOrPathQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty && !queryLooksLikePath else { return standaloneConversations }
        return standaloneConversations.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    // MARK: - Smart Path Resolution

    func resolveInputToURL(_ rawInput: String) -> URL? {
        var text = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if let openParen = text.range(of: "]("),
           let closeParen = text.range(of: ")", range: openParen.upperBound..<text.endIndex) {
            text = String(text[openParen.upperBound..<closeParen.lowerBound])
        }

        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`<> "))

        if let hashRange = text.range(of: "#L") {
            text = String(text[..<hashRange.lowerBound])
        }

        if text.lowercased().hasPrefix("file://") {
            if let url = URL(string: text), url.isFileURL {
                return url.standardizedFileURL
            }
            let stripped = text.replacingOccurrences(of: "file://", with: "")
            let decoded = stripped.removingPercentEncoding ?? stripped
            return URL(fileURLWithPath: decoded).standardizedFileURL
        }

        text = text.removingPercentEncoding ?? text

        if text.hasPrefix("~") {
            return URL(fileURLWithPath: (text as NSString).expandingTildeInPath).standardizedFileURL
        }
        if text.hasPrefix("/") {
            return URL(fileURLWithPath: text).standardizedFileURL
        }
        if text.hasPrefix(".gemini") {
            return homeDir.appendingPathComponent(text).standardizedFileURL
        }
        if text.hasPrefix("antigravity/") {
            return homeDir.appendingPathComponent(".gemini").appendingPathComponent(text).standardizedFileURL
        }
        if text.hasPrefix("scratch/") || text.hasPrefix("brain/") {
            return homeDir.appendingPathComponent(".gemini/antigravity").appendingPathComponent(text).standardizedFileURL
        }
        if UUID(uuidString: text) != nil {
            let candidate = homeDir.appendingPathComponent(".gemini/antigravity/brain/\(text)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    // MARK: - Finder Actions

    func openInFinder(_ url: URL, revealInParentIfDirectory: Bool = false) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
                postToast("已打开上级目录：\(parent.lastPathComponent)")
            } else {
                postToast("路径不存在：\(url.lastPathComponent)")
            }
            return
        }

        if isDir.boolValue && !revealInParentIfDirectory {
            NSWorkspace.shared.open(url)
            postToast("已在访达打开：\(url.lastPathComponent)")
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            postToast("已在访达定位：\(url.lastPathComponent)")
        }
    }

    func jumpToCustomInput() {
        guard let target = resolvedCustomURL else {
            postToast("未找到有效本地路径")
            return
        }
        openInFinder(target)
    }

    func toggleFinderHiddenFiles() {
        let newValue = !finderShowsHiddenFiles
        let writeProc = Process()
        writeProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        writeProc.arguments = ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", newValue ? "true" : "false"]
        try? writeProc.run()
        writeProc.waitUntilExit()

        let restartFinder = Process()
        restartFinder.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        restartFinder.arguments = ["Finder"]
        try? restartFinder.run()

        finderShowsHiddenFiles = newValue
        postToast(newValue ? "已开启访达显示隐藏文件" : "已恢复默认隐藏点文件")
    }

    // MARK: - Project <-> Conversation Matching Engine

    func checkClipboardForPath() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = pb.changeCount

        guard let raw = pb.string(forType: .string), raw.count < 1024 else {
            clipboardDetectedURL = nil
            return
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksRelevant = trimmed.contains(".gemini") || trimmed.contains("antigravity") ||
            trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") || trimmed.hasPrefix("file://")

        guard looksRelevant,
              let url = resolveInputToURL(trimmed),
              FileManager.default.fileExists(atPath: url.path) else {
            clipboardDetectedURL = nil
            return
        }
        clipboardDetectedURL = url
    }

    private func buildShortcuts() {
        shortcuts = [
            AntigravityShortcut(id: "scratch", title: "Scratch", symbol: "folder.fill", url: homeDir.appendingPathComponent(".gemini/antigravity/scratch")),
            AntigravityShortcut(id: "brain", title: "Brain", symbol: "brain.head.profile", url: homeDir.appendingPathComponent(".gemini/antigravity/brain")),
            AntigravityShortcut(id: "gemini", title: ".gemini", symbol: "eye.fill", url: homeDir.appendingPathComponent(".gemini")),
            AntigravityShortcut(id: "plugins", title: "Plugins", symbol: "puzzlepiece.extension.fill", url: homeDir.appendingPathComponent(".gemini/config/plugins"))
        ]
    }

    private struct DBConvMeta {
        let id: String
        let title: String
        let isRunning: Bool
        let workspaceURI: String
        let bodySnippet: String
    }

    private func loadProjectsAndMatchedConversations() {
        let scratchRoot = homeDir.appendingPathComponent(".gemini/antigravity/scratch")
        let brainRoot = homeDir.appendingPathComponent(".gemini/antigravity/brain")
        let dbPath = homeDir.appendingPathComponent(".gemini/antigravity/conversation_summaries.db").path

        // 1. Discover local Scratch project folders
        var scratchMap: [String: (url: URL, date: Date)] = [:]
        if let urls = try? FileManager.default.contentsOfDirectory(
            at: scratchRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for url in urls {
                let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                guard vals?.isDirectory == true else { continue }
                let name = url.lastPathComponent
                if name.hasSuffix(".app") { continue }
                scratchMap[name] = (url, vals?.contentModificationDate ?? .distantPast)
            }
        }

        // 2. Query SQLite for top-level conversations + FTS body text for project path extraction
        var convMetas: [String: DBConvMeta] = [:]
        if FileManager.default.fileExists(atPath: dbPath) {
            var db: OpaquePointer? = nil
            if sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db {
                sqlite3_busy_timeout(db, 120)
                let sql = """
                    SELECT s.conversation_id, s.title, s.preview, s.status, s.not_fully_idle, s.workspace_uris,
                           substr(COALESCE(GROUP_CONCAT(f.agent_body, ' '), ''), 1, 6000)
                    FROM conversation_summaries s
                    LEFT JOIN conversations_fts f ON f.conversation_id = s.conversation_id
                    WHERE s.nesting_depth = 0
                    GROUP BY s.conversation_id
                    ORDER BY s.last_modified_time DESC
                    LIMIT 30;
                    """
                var stmt: OpaquePointer? = nil
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        guard let idC = sqlite3_column_text(stmt, 0) else { continue }
                        let cid = String(cString: idC)
                        let t = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                        let p = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
                        let st = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
                        let busy = sqlite3_column_int(stmt, 4) != 0
                        let ws = sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? ""
                        let body = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? ""

                        let label = !t.isEmpty ? t : (!p.isEmpty ? String(p.prefix(32)) : "")
                        if label.isEmpty || label.lowercased() == "hi" { continue }

                        convMetas[cid] = DBConvMeta(
                            id: cid,
                            title: label,
                            isRunning: st == "CASCADE_RUN_STATUS_RUNNING" || busy,
                            workspaceURI: ws,
                            bodySnippet: body
                        )
                    }
                    sqlite3_finalize(stmt)
                }
                sqlite3_close(db)
            }
        }

        // 3. Build conversation items and match each to its project folder
        var groupedByProjectPath: [String: (name: String, url: URL, date: Date, convs: [AntigravityBrainItem])] = [:]
        for (name, info) in scratchMap {
            groupedByProjectPath[info.url.standardizedFileURL.path] = (name, info.url, info.date, [])
        }

        var unmatchedConvs: [AntigravityBrainItem] = []

        for (cid, meta) in convMetas {
            let brainDir = brainRoot.appendingPathComponent(cid)
            guard FileManager.default.fileExists(atPath: brainDir.path) else { continue }
            let vals = try? brainDir.resourceValues(forKeys: [.contentModificationDateKey])
            let modDate = vals?.contentModificationDate ?? .distantPast
            let artCount = Self.countVisibleArtifacts(in: brainDir)

            let matchedProj = matchConversationToProject(meta: meta, scratchMap: scratchMap)

            let item = AntigravityBrainItem(
                id: cid,
                title: meta.title,
                isRunning: meta.isRunning,
                folderURL: brainDir,
                matchedProjectName: matchedProj?.name,
                matchedProjectURL: matchedProj?.url,
                modifiedDate: modDate,
                artifactCount: artCount
            )

            if let proj = matchedProj {
                let key = proj.url.standardizedFileURL.path
                if var existing = groupedByProjectPath[key] {
                    existing.convs.append(item)
                    if modDate > existing.date { existing.date = modDate }
                    groupedByProjectPath[key] = existing
                } else {
                    groupedByProjectPath[key] = (proj.name, proj.url, modDate, [item])
                }
            } else {
                unmatchedConvs.append(item)
            }
        }

        var groups: [AntigravityProjectGroup] = groupedByProjectPath.values.map { entry in
            let sortedConvs = entry.convs.sorted { a, b in
                if a.isRunning != b.isRunning { return a.isRunning }
                return a.modifiedDate > b.modifiedDate
            }
            return AntigravityProjectGroup(
                id: entry.url.path,
                projectName: entry.name,
                projectURL: entry.url,
                conversations: sortedConvs,
                latestDate: entry.date
            )
        }

        groups.sort { a, b in
            if a.hasRunningConversation != b.hasRunningConversation { return a.hasRunningConversation }
            if a.conversations.isEmpty != b.conversations.isEmpty { return !a.conversations.isEmpty }
            return a.latestDate > b.latestDate
        }

        unmatchedConvs.sort { a, b in
            if a.isRunning != b.isRunning { return a.isRunning }
            return a.modifiedDate > b.modifiedDate
        }

        projectGroups = Array(groups.prefix(12))
        standaloneConversations = Array(unmatchedConvs.prefix(10))
    }

    private func matchConversationToProject(
        meta: DBConvMeta,
        scratchMap: [String: (url: URL, date: Date)]
    ) -> (name: String, url: URL)? {
        // 1. Explicit workspace_uris (excluding ephemeral /private/var/folders)
        if !meta.workspaceURI.isEmpty,
           let data = meta.workspaceURI.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
           let firstURI = arr.first,
           !firstURI.contains("/private/var/folders/"),
           let url = resolveInputToURL(firstURI),
           FileManager.default.fileExists(atPath: url.path) {
            return (url.lastPathComponent, url)
        }

        // 2. Exact `/scratch/<ProjectName>` reference inside conversation transcript FTS
        for (projName, info) in scratchMap {
            if meta.bodySnippet.contains("/scratch/\(projName)") {
                return (projName, info.url)
            }
        }

        // 3. Normalized alphanumeric match between conversation title & scratch folder name
        let normTitle = Self.normalizeToken(meta.title)
        if normTitle.count >= 4 {
            for (projName, info) in scratchMap {
                let normProj = Self.normalizeToken(projName)
                if normProj.count >= 4 && (normTitle.contains(normProj) || normProj.contains(normTitle)) {
                    return (projName, info.url)
                }
            }
        }

        return nil
    }

    private static func normalizeToken(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func countVisibleArtifacts(in dir: URL) -> Int {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        let skip: Set<String> = ["browser_evidence", "browser_sandbox"]
        return children.filter { url in
            let n = url.lastPathComponent
            return !skip.contains(n) && !n.hasSuffix(".resolved") && !n.hasSuffix(".metadata.json")
        }.count
    }

    private func refreshFinderHiddenFilesFlag() {
        let val = CFPreferencesCopyAppValue("AppleShowAllFiles" as CFString, "com.apple.finder" as CFString)
        if let boolVal = val as? Bool {
            finderShowsHiddenFiles = boolVal
        } else if let strVal = val as? String {
            finderShowsHiddenFiles = (strVal as NSString).boolValue
        } else {
            finderShowsHiddenFiles = false
        }
    }

    private func postToast(_ text: String) {
        feedbackToast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.feedbackToast == text {
                self?.feedbackToast = nil
            }
        }
    }
}
