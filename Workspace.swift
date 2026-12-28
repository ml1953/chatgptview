import AppKit
import Combine

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String
    var text: String
    var delivery: String?
    var workingDirectory: String?
    var originalDraft: String?
    var originalFiles: [String]?
    var outcome: String?
    var elapsed: Int?

    static func outgoing(_ draft: String, files: [String]) -> Entry {
        Entry(role: "你", text: ([draft] + files.map { "📎 " + $0 }).joined(separator: "\n"),
              delivery: "排队中", originalDraft: files.isEmpty ? nil : draft, originalFiles: files.isEmpty ? nil : files)
    }

    mutating func recoverPending() {
        switch delivery {
        case "排队中": delivery = "未发送"
        case "发送中": delivery = "发送状态未知"
        default: break
        }
    }
}

struct Chat: Codable, Identifiable {
    var id = UUID()
    var thread: String?
    var entries: [Entry] = []
    var draft = ""
    var attachments: [String] = []
    var customTitle: String?
    var pinned: Bool?
    var archived: Bool?
    var unread: Bool?
    var lastFailed: Bool?
    var lastActivity: Date?
    var title: String {
        if let name = customTitle, !name.isEmpty { return name }
        guard let first = entries.first else { return "新对话" }
        return String(first.text.prefix(32)).replacingOccurrences(of: "\n", with: " ")
    }
}

struct Project: Codable, Identifiable {
    var id = UUID()
    var name: String
    var folders: [String] = []
    var instructions = ""
    var model = ""
    var effort = ""
    var serviceTier: String?
    var access = Access.ask
    // Explicit read-only networking also needs the CLI's per-turn sandbox policy.
    var usesExec: Bool { access == .readOnly && !network }
    var network = false
    var chats = [Chat()]
    var lastChatID: UUID?
}

struct CodexOption: Equatable, Identifiable {
    let id: String
    let name: String
    let description: String
}

struct CodexModel: Equatable, Identifiable {
    let id: String
    let displayName: String
    let description: String
    let serviceTiers: [CodexOption]
    let defaultServiceTier: String
    let reasoningOptions: [CodexOption]
    let defaultReasoningEffort: String

    init?(_ item: Object) {
        guard let id = item["model"] as? String, !id.isEmpty else { return nil }
        self.id = id
        let name = item["displayName"] as? String ?? ""
        displayName = name.isEmpty ? id : name
        description = item["description"] as? String ?? ""
        defaultServiceTier = item["defaultServiceTier"] as? String ?? ""
        defaultReasoningEffort = item["defaultReasoningEffort"] as? String ?? ""
        serviceTiers = (item["serviceTiers"] as? [Object] ?? []).compactMap { tier in
            guard let id = tier["id"] as? String, !id.isEmpty else { return nil }
            let name = tier["name"] as? String ?? ""
            return CodexOption(id: id, name: name.isEmpty ? id : name,
                               description: tier["description"] as? String ?? "")
        }
        reasoningOptions = (item["supportedReasoningEfforts"] as? [Object] ?? []).compactMap { option in
            guard let id = option["reasoningEffort"] as? String, !id.isEmpty else { return nil }
            return CodexOption(id: id, name: id, description: option["description"] as? String ?? "")
        }
    }
}

struct ChatHit: Identifiable, Equatable {
    let projectID: UUID
    let chatID: UUID
    let entryID: UUID?
    let snippet: String
    var id: UUID { entryID ?? chatID }

    static func excerpt(_ text: String, matching query: String) -> String? {
        guard !query.isEmpty, let range = text.range(of: query, options: [.caseInsensitive], locale: .current) else { return nil }
        let start = text.index(range.lowerBound, offsetBy: -9, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 32, limitedBy: text.endIndex) ?? text.endIndex
        return (start == text.startIndex ? "" : "…") + text[start..<end].replacingOccurrences(of: "\n", with: " ")
            + (end == text.endIndex ? "" : "…")
    }
}

extension Project {
    var recentChats: [Chat] {
        chats.enumerated().sorted { a, b in
            let pinned = a.element.pinned == true
            if pinned != (b.element.pinned == true) { return pinned }
            let left = a.element.lastActivity ?? .distantPast
            let right = b.element.lastActivity ?? .distantPast
            return left == right ? a.offset < b.offset : left > right
        }.map { $0.element }
    }
}

struct Library: Codable {
    var projects = [Project(name: "我的项目")]
    var projectIndex = 0
    var chatIndex = 0

    func matches(_ query: String, only chatID: UUID? = nil) -> [ChatHit] {
        guard !query.isEmpty else { return [] }
        var hits = [ChatHit]()
        for project in projects {
            for chat in project.recentChats where chatID == nil || chat.id == chatID {
                let previous = hits.count
                for entry in chat.entries.reversed() {
                    if Task.isCancelled { return [] }
                    if let text = ChatHit.excerpt(entry.text, matching: query) {
                        hits.append(ChatHit(projectID: project.id, chatID: chat.id, entryID: entry.id, snippet: text))
                    }
                }
                if hits.count == previous, chatID == nil, let text = ChatHit.excerpt(chat.title, matching: query) {
                    hits.append(ChatHit(projectID: project.id, chatID: chat.id, entryID: nil, snippet: text))
                }
            }
        }
        return hits
    }
}

struct Engine {
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let versions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nvm/versions/node")
        let nodes = (try? FileManager.default.contentsOfDirectory(atPath: versions.path)) ?? []
        let paths = nodes.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { versions.appendingPathComponent($0 + "/bin").path }
        // Finder does not inherit PATH additions from an interactive shell.
        let tools = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChatGptView/Tools", isDirectory: true)
        let search = paths + ["/usr/local/bin", "/opt/homebrew/bin", env["PATH"] ?? "/usr/bin:/bin", tools.path]
        env["PATH"] = search.joined(separator: ":")
        return env
    }

    static func configureCLI(_ process: Process, arguments: [String], directory: URL) {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.environment = environment
        process.arguments = ["codex"] + arguments
        process.currentDirectoryURL = directory
    }

    static func isImage(_ path: String) -> Bool {
        ["png", "jpg", "jpeg", "webp"].contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    static func prompt(project: Project, chat: Chat, directory: URL) -> String {
        var parts = [String]()
        if !project.instructions.isEmpty { parts.append(project.instructions) }
        if project.folders.count > 1 { parts.append("其他项目目录：\n" + project.folders.dropFirst().joined(separator: "\n")) }
        if project.access == .readOnly {
            parts.append("当前项目只读。如果任务需要写入文件，说明需要切换至按需审批，并指出能在只读状态下先完成的检查。")
        } else {
            parts.append("用户要求制作成品时，请检查项目素材和本机工具，实际生成文件，验证可用性并提供本地文件链接。工具缺失或失败时主动尝试其他可行方法。若仍有障碍，说明已尝试的方法和具体原因。用户只要求咨询或方案时遵循其要求。")
            let destination = directory.path
            parts.append("最终交付物默认保存在项目文件夹：\(destination)。用户明确指定其他位置时遵循其要求。临时文件、下载依赖和缓存放在临时目录或应用数据目录。写文件前检查是否已有同名文件，按用户意图更新或另存，避免误覆盖。目标目录无法写入时说明原因，按需申请权限。完成后确认文件实际存在并可用，再提供指向实际位置的链接。")
            if project.access.canRequestApproval {
                parts.append("任务需要额外权限时，通过工具向用户申请。若沙盒阻止了必要的依赖下载或命令，请说明用途并申请一次授权，等待用户决定。优先使用项目或临时目录，避免修改系统环境。")
            }
        }
        let files = chat.attachments.filter { !isImage($0) }
        if !files.isEmpty { parts.append("请按任务需要读取以下本地文件：\n" + files.joined(separator: "\n")) }
        return (parts + [chat.draft]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

// A running session keeps its original project and chat while selection changes.
final class Conversation {
    private unowned let workspace: Workspace
    let projectID: UUID
    let chatID: UUID
    private var projectIndex: Int { workspace.library.projects.firstIndex { $0.id == projectID }! }
    private var chatIndex: Int { project.chats.firstIndex { $0.id == chatID }! }

    init(workspace: Workspace, projectID: UUID, chatID: UUID) {
        self.workspace = workspace
        self.projectID = projectID
        self.chatID = chatID
    }

    var project: Project { workspace.library.projects[projectIndex] }
    var chat: Chat {
        get { project.chats[chatIndex] }
        set {
            workspace.library.projects[projectIndex].chats[chatIndex] = newValue
            workspace.scheduleSave()
        }
    }
    var notice: String {
        get { workspace.notice }
        set { workspace.notice = newValue }
    }
    var selectedEffort: String { workspace.effort(for: project) }
    var workingDirectory: URL { workspace.directory(for: project) }
    var signedIn: Bool { workspace.signedIn }
    var busy: Bool { workspace.loginBusy || running }
    var running: Bool { session != nil }
    var permissionPending: Bool { activeAccess.map { $0 != project.access } ?? false }
    var canSteer: Bool { running && !permissionPending && !project.usesExec }
    private var session: ConversationSession? {
        willSet { workspace.objectWillChange.send() }
    }
    private var queue: [(id: UUID, draft: String, attachments: [String])] = []
    private(set) var activeAccess: Access? {
        willSet { workspace.objectWillChange.send() }
    }
    var question: CLIQuestion? {
        willSet { workspace.objectWillChange.send() }
    }
    var requests: [CLIQuestions] = []
    var approvals: [CLIApproval] = [] {
        willSet { workspace.objectWillChange.send() }
    }

    func decide(_ item: CLIApproval, allow: Bool) {
        guard !stopping, approvals.first?.id == item.id else { return }
        let pending = approvals.removeFirst()
        pending.reply(allow)
    }

    func save() { workspace.save() }
    func append(_ role: String, _ text: String) {
        chat.entries.append(Entry(role: role, text: text, workingDirectory: workingDirectory.path))
    }
    private(set) var startedAt: Date?
    private var taskMessage: UUID?
    private var outputStart = 0
    var progress: String {
        if stopping { return "正在停止" }
        if !approvals.isEmpty { return "等待你的审批" }
        if question != nil { return "等待你的回答" }
        let entries = chat.entries
        guard let latest = entries.dropFirst(outputStart).last(where: { $0.role != "你" }) else {
            return "等待响应"
        }
        switch latest.role {
        case "执行中": return "正在执行命令"
        case "准备修改":
            let path = latest.text.split(separator: "\n").first.map(String.init) ?? ""
            return path.isEmpty ? "正在修改文件" : "正在修改 " + URL(fileURLWithPath: path).lastPathComponent
        case "进度": return String(latest.text.prefix(120)).replacingOccurrences(of: "\n", with: " ")
        case "Codex": return "正在生成回复"
        case "错误": return "任务出错"
        default: return "处理中"
        }
    }

    private var continueAfterStop = false
    var stopping: Bool { session?.stopping == true }
    var queuedIDs: [UUID] { queue.map { $0.id } }

    func moveEarlier(_ id: UUID) {
        guard let index = queue.firstIndex(where: { $0.id == id }), index > 0 else { return }
        workspace.objectWillChange.send()
        queue.swapAt(index, index - 1)
    }

    func stop(continueQueue: Bool = false) {
        continueAfterStop = continueQueue
        workspace.objectWillChange.send()
        approvals.removeAll()
        session?.stop()
    }

    func send(queued: Bool = false) {
        guard !busy || running, !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard signedIn else { return }
        let directory = workingDirectory
        do {
            if project.folders.isEmpty { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
            for path in project.folders + chat.attachments where !FileManager.default.isReadableFile(atPath: path) {
                notice = "无法访问 \(path)，请重新选择。"
                return
            }
        } catch { notice = error.localizedDescription; return }
        guard session?.stopping != true else { return }
        let entry = Entry.outgoing(chat.draft, files: chat.attachments)
        chat.entries.append(entry)
        chat.archived = nil
        chat.unread = nil
        chat.lastFailed = nil
        chat.lastActivity = Date()
        let input = (id: entry.id, draft: chat.draft, attachments: chat.attachments)
        chat.draft = ""
        chat.attachments = []
        if let active = session, canSteer, !queued {
            var message = chat
            message.draft = input.draft
            message.attachments = input.attachments
            active.submit(entry.id, chat: message, queued: false)
        } else {
            queue.append(input)
            startQueuedTurn()
        }
        save()
    }

    private func startQueuedTurn() {
        guard session == nil, !queue.isEmpty else { return }
        let next: ConversationSession
        if project.usesExec {
            next = CLIExecution(workspace: self, directory: workingDirectory)
        } else {
            let interactive = InteractiveCLI(workspace: self, directory: workingDirectory)
            do { try interactive.start() }
            catch {
                notice = error.localizedDescription
                discardQueue()
                return
            }
            next = interactive
        }
        let input = queue.removeFirst()
        var message = chat
        message.draft = input.draft
        message.attachments = input.attachments
        taskMessage = input.id
        outputStart = chat.entries.count
        startedAt = Date()
        session = next
        activeAccess = project.access
        next.submit(input.id, chat: message, queued: false)
    }

    func requeue(_ messages: [(id: UUID, draft: String, attachments: [String])]) {
        for message in messages { setDelivery(message.id, "排队中") }
        queue.insert(contentsOf: messages, at: 0)
    }

    private func discardQueue() {
        for input in queue { setDelivery(input.id, "未发送") }
        queue.removeAll()
    }

    func setDelivery(_ id: UUID, _ value: String?) {
        if let index = chat.entries.lastIndex(where: { $0.id == id }) {
            chat.entries[index].delivery = value
        }
    }

    func cancelQueued(_ id: UUID) {
        if let index = queue.firstIndex(where: { $0.id == id }) {
            queue.remove(at: index)
            setDelivery(id, "已取消")
        } else { session?.cancelQueued(id) }
    }

    func finished(_ sender: ConversationSession, success: Bool) {
        guard session === sender else { return }
        clearQuestions()
        approvals.removeAll()
        if let start = startedAt, let id = taskMessage,
           let index = chat.entries.lastIndex(where: { $0.id == id }) {
            var entry = chat.entries[index]
            entry.outcome = sender.stopping ? "已停止" : (success ? "已完成" : "未完成")
            entry.elapsed = max(0, Int(Date().timeIntervalSince(start)))
            chat.entries[index] = entry
        }
        startedAt = nil
        taskMessage = nil
        chat.lastActivity = Date()
        session = nil
        activeAccess = nil
        let resume = sender.stopping && continueAfterStop
        continueAfterStop = false
        if !resume && (!success || sender.stopping) { discardQueue() }
        if !queue.isEmpty { startQueuedTurn() }
        else if !sender.stopping && (workspace.chat.id != chatID || !workspace.isVisible()) {
            chat.unread = true
            chat.lastFailed = !success
        }
        save()
    }

}

final class Workspace: ObservableObject {
    @Published var library = Library()
    var isVisible: () -> Bool = { true }
    func markRead() {
        if chat.unread == true { chat.unread = nil }
    }
    var attentionCount: Int {
        library.projects.reduce(0) { count, project in
            count + project.chats.filter { $0.unread == true || waiting(chat: $0.id) }.count
        }
    }
    @Published fileprivate var loginBusy = false
    var busy: Bool { loginBusy || running }
    var question: CLIQuestion? { conversations[chat.id]?.question }
    @Published var status = "正在检查登录状态"
    @Published var notice = ""
    @Published var signedIn = false
    @Published var models: [CodexModel] = []
    @Published var defaultModel = ""
    @Published var loadingModels = false
    private var catalog: CodexServer?

    var selectedModel: String {
        let custom = project.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? defaultModel : custom
    }

    var selectedModelInfo: CodexModel? {
        models.first { $0.id == selectedModel }
    }

    var selectedEffort: String { effort(for: project) }

    fileprivate func effort(for project: Project) -> String {
        let modelID = project.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !project.effort.isEmpty,
              let model = models.first(where: { $0.id == (modelID.isEmpty ? defaultModel : modelID) }) else { return project.effort }
        return model.reasoningOptions.contains(where: { $0.id == project.effort })
            ? project.effort : model.defaultReasoningEffort
    }

    func refreshModels() {
        catalog?.close()
        let server = CodexServer()
        catalog = server
        loadingModels = true
        var availableModels: [CodexModel] = []
        var preferred = ""
        var fallback = ""
        func finish(_ error: String?) {
            guard self.catalog === server else { return }
            self.catalog = nil
            server.close()
            self.loadingModels = false
            if let error = error {
                self.notice = error
            } else {
                self.models = availableModels
                self.defaultModel = preferred.isEmpty ? fallback : preferred
            }
        }
        do {
            try server.start(in: root, receive: { event in
                guard self.catalog === server, let id = event["id"] as? Int else { return }
                let result = event["result"] as? Object
                switch id {
                case 1:
                    guard result != nil else { finish("Codex 初始化失败"); return }
                    server.send(["method": "initialized"])
                    server.send(["id": 2, "method": "config/read", "params": Object()])
                case 2:
                    preferred = (result?["config"] as? Object)?["model"] as? String ?? ""
                    server.send(["id": 3, "method": "model/list", "params": ["includeHidden": false]])
                case 3:
                    guard let page = result?["data"] as? [Object] else {
                        finish("模型列表读取失败，可刷新列表或手动输入模型 ID。")
                        return
                    }
                    for item in page {
                        guard let model = CodexModel(item) else { continue }
                        if !availableModels.contains(where: { $0.id == model.id }) {
                            availableModels.append(model)
                        }
                        if item["isDefault"] as? Bool == true { fallback = model.id }
                    }
                    if let cursor = result?["nextCursor"] as? String, !cursor.isEmpty {
                        server.send(["id": 3, "method": "model/list", "params": ["cursor": cursor]])
                    } else { finish(nil) }
                default: break
                }
            }, failure: { finish($0) })
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                finish("读取模型列表超时，请刷新重试。")
            }
        } catch { finish(error.localizedDescription) }
    }
    private let root: URL
    private var database: URL { root.appendingPathComponent("projects.json") }
    private var task: Process?
    private var cancelled = false
    private let disk = DispatchQueue(label: "chatgptview.projects", qos: .utility)
    private var saveJob: DispatchWorkItem?
    private var loadFailed = false
    private var conversations: [UUID: Conversation] = [:]
    private var conversation: Conversation {
        if let existing = conversations[chat.id] { return existing }
        let value = Conversation(workspace: self, projectID: project.id, chatID: chat.id)
        conversations[chat.id] = value
        return value
    }
    var activeAccess: Access? { conversations[chat.id]?.activeAccess }
    var permissionPending: Bool { activeAccess.map { $0 != project.access } ?? false }
    var canSteer: Bool { running && !permissionPending && !project.usesExec }
    var startedAt: Date? { conversations[chat.id]?.startedAt }
    var progress: String { conversations[chat.id]?.progress ?? "" }
    @Published private(set) var focusRequest = UUID()
    var stopping: Bool { conversations[chat.id]?.stopping == true }
    var queuedIDs: [UUID] { conversations[chat.id]?.queuedIDs ?? [] }
    func moveEarlier(_ id: UUID) { conversation.moveEarlier(id) }
    var approval: CLIApproval? { conversations[chat.id]?.approvals.first }
    func decide(_ item: CLIApproval, allow: Bool) {
        conversations[chat.id]?.decide(item, allow: allow)
    }
    func awaitingApproval(_ id: UUID) -> Bool { conversations[id]?.approvals.first != nil }
    func waiting(chat id: UUID) -> Bool { awaitingApproval(id) || conversations[id]?.question != nil }
    func waitingChat(in project: Project) -> Int? {
        project.chats.firstIndex { awaitingApproval($0.id) } ?? project.chats.firstIndex { waiting(chat: $0.id) }
    }

    func recover(_ id: UUID, resend: Bool = false) {
        guard let entry = chat.entries.first(where: { $0.id == id && $0.role == "你" }),
              entry.delivery != "发送中" else { return }
        let state = entry.delivery
        guard !resend || state == "未发送" else { return }
        guard chat.draft.isEmpty && chat.attachments.isEmpty else {
            notice = "输入框里还有草稿或附件，请先处理后再恢复。"
            return
        }
        if state == "排队中" {
            guard queuedIDs.contains(id) else { return }
            cancelQueued(id)
        }
        chat.draft = entry.originalDraft ?? entry.text
        chat.attachments = entry.originalFiles ?? []
        focusRequest = UUID()
        if resend && state == "未发送" {
            guard !busy && signedIn else {
                notice = "消息已恢复。请在登录且当前任务结束后发送。"
                return
            }
            send()
        }
    }

    var anyRunning: Bool { conversations.values.contains { $0.running } }
    func isRunning(project id: UUID) -> Bool {
        conversations.values.contains { $0.projectID == id && $0.running }
    }
    func isRunning(chat id: UUID) -> Bool { conversations[id]?.running == true }

    func changeAccess(_ access: Access) {
        project.access = access
        save()
    }

    init(root: URL) {
        self.root = root
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if FileManager.default.fileExists(atPath: database.path) {
                var saved = try JSONDecoder().decode(Library.self, from: Data(contentsOf: database))
                guard saved.projects.indices.contains(saved.projectIndex),
                      saved.projects.allSatisfy({ !$0.chats.isEmpty }),
                      saved.projects[saved.projectIndex].chats.indices.contains(saved.chatIndex) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                for project in saved.projects.indices {
                    for chat in saved.projects[project].chats.indices {
                        var entries = saved.projects[project].chats[chat].entries
                        for index in entries.indices { entries[index].recoverPending() }
                        saved.projects[project].chats[chat].entries = entries
                    }
                }
                saved.projects[saved.projectIndex].lastChatID = saved.projects[saved.projectIndex].chats[saved.chatIndex].id
                library = saved
            }
        } catch {
            loadFailed = true
            notice = "无法读取项目，已暂停保存以保护原文件。\(error.localizedDescription)"
        }
    }

    var project: Project {
        get { library.projects[library.projectIndex] }
        set {
            let index = library.projectIndex
            library.projects[index] = newValue
            scheduleSave()
        }
    }

    var chat: Chat {
        get { project.chats[library.chatIndex] }
        set {
            let index = library.chatIndex
            project.chats[index] = newValue
        }
    }

    fileprivate func scheduleSave() {
        saveJob?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.save() }
        saveJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: job)
    }

    func save() {
        guard !loadFailed else { return }
        saveJob?.cancel()
        saveJob = nil
        let snapshot = library
        let destination = database
        disk.async { [weak self] in
            do { try JSONEncoder().encode(snapshot).write(to: destination, options: .atomic) }
            catch {
                DispatchQueue.main.async { self?.notice = "保存失败：\(error.localizedDescription)" }
            }
        }
    }

    func flush() {
        save()
        disk.sync {}
    }

    func select(_ index: Int, chat requested: Int? = nil) {
        guard library.projects.indices.contains(index) else { return }
        let target = library.projects[index]
        let chat = requested ?? target.chats.firstIndex { $0.id == target.lastChatID } ?? 0
        guard target.chats.indices.contains(chat) else { return }
        var next = library
        next.projectIndex = index
        next.chatIndex = chat
        next.projects[index].lastChatID = target.chats[chat].id
        next.projects[index].chats[chat].unread = nil
        library = next
        scheduleSave()
    }

    func create(_ name: String) {
        library.projects.append(Project(name: name))
        select(library.projects.count - 1)
    }

    func updateChat(_ id: UUID, change: (inout Chat) -> Void) {
        guard let index = project.chats.firstIndex(where: { $0.id == id }) else { return }
        var copy = project.chats[index]
        change(&copy)
        project.chats[index] = copy
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard !isRunning(chat: id), let index = project.chats.firstIndex(where: { $0.id == id }),
              (project.chats[index].archived == true) != archived else { return }
        var next = library
        let p = next.projectIndex
        next.projects[p].chats[index].archived = archived
        if archived && next.chatIndex == index {
            if let active = next.projects[p].recentChats.first(where: { $0.archived != true }),
               let position = next.projects[p].chats.firstIndex(where: { $0.id == active.id }) {
                next.chatIndex = position
            } else {
                next.projects[p].chats.insert(Chat(), at: 0)
                next.chatIndex = 0
            }
            next.projects[p].lastChatID = next.projects[p].chats[next.chatIndex].id
        }
        library = next
        save()
    }

    func newChat() {
        if let empty = project.chats.firstIndex(where: {
            $0.archived != true && $0.entries.isEmpty && $0.thread == nil && $0.draft.isEmpty && $0.attachments.isEmpty &&
            $0.customTitle == nil && $0.pinned != true && !isRunning(chat: $0.id)
        }) {
            select(library.projectIndex, chat: empty)
            return
        }
        project.chats.insert(Chat(lastActivity: Date()), at: 0)
        select(library.projectIndex, chat: 0)
    }

    func removeProject(_ id: UUID) {
        guard let target = library.projects.first(where: { $0.id == id }), !isRunning(project: id) else { return }
        let alert = NSAlert()
        alert.messageText = "删除项目“\(target.name)”？"
        alert.informativeText = "将删除此项目及其本地对话记录。关联文件夹、生成的文件和 Codex 会话将保留。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除项目")
        guard alert.runModal() == .alertSecondButtonReturn,
              let index = library.projects.firstIndex(where: { $0.id == id }), !isRunning(project: id) else { return }
        var next = library
        for chat in next.projects[index].chats { conversations.removeValue(forKey: chat.id) }
        next.projects.remove(at: index)
        if next.projects.isEmpty {
            next = Library()
        } else if next.projectIndex == index {
            next.projectIndex = min(index, next.projects.count - 1)
            let target = next.projects[next.projectIndex]
            next.chatIndex = target.chats.firstIndex { $0.id == target.lastChatID } ?? 0
        } else if index < next.projectIndex {
            next.projectIndex -= 1
        }
        library = next
        save()
    }

    func removeChat(project projectIndex: Int, chat chatIndex: Int) {
        guard library.projects.indices.contains(projectIndex),
              library.projects[projectIndex].chats.indices.contains(chatIndex),
              !isRunning(chat: library.projects[projectIndex].chats[chatIndex].id) else { return }
        let chat = library.projects[projectIndex].chats[chatIndex]
        let alert = NSAlert()
        alert.messageText = "删除对话？"
        alert.informativeText = "“\(chat.title)”的本地对话记录将被删除，关联文件和 Codex 会话将保留。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除")
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        var next = library
        conversations.removeValue(forKey: chat.id)
        next.projects[projectIndex].chats.remove(at: chatIndex)
        if next.projects[projectIndex].chats.isEmpty {
            next.projects[projectIndex].chats = [Chat()]
            if next.projectIndex == projectIndex { next.chatIndex = 0 }
        } else if next.projectIndex == projectIndex {
            if next.chatIndex == chatIndex {
                next.chatIndex = min(chatIndex, next.projects[projectIndex].chats.count - 1)
            } else if next.chatIndex > chatIndex {
                next.chatIndex -= 1
            }
        }
        next.projects[next.projectIndex].lastChatID = next.projects[next.projectIndex].chats[next.chatIndex].id
        library = next
        save()
    }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            let file = url.resolvingSymlinksInPath()
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.path, isDirectory: &directory),
                  !directory.boolValue, FileManager.default.isReadableFile(atPath: file.path) else {
                notice = "请添加可读取的文件。文件夹请通过顶部的项目文件夹按钮添加。"
                continue
            }
            if !chat.attachments.contains(file.path) { chat.attachments.append(file.path) }
        }
    }

    func pasteImage(_ data: Data) {
        do {
            let folder = root.appendingPathComponent("PastedImages")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(UUID().uuidString + ".png")
            try data.write(to: file, options: .withoutOverwriting)
            attach([file])
        } catch { notice = "无法粘贴图片，" + error.localizedDescription }
    }

    func choose(folders: Bool) {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = folders
        picker.canChooseFiles = !folders
        picker.canCreateDirectories = folders
        picker.allowsMultipleSelection = true
        picker.prompt = folders ? "添加到项目" : "附加"
        guard picker.runModal() == .OK else { return }
        for url in picker.urls {
            let path = url.resolvingSymlinksInPath().path
            if folders {
                if !project.folders.contains(path) { project.folders.append(path) }
            } else if !chat.attachments.contains(path) { chat.attachments.append(path) }
        }
        save()
    }

    var running: Bool { conversations[chat.id]?.running == true }

    var projectDataDirectory: URL { root.appendingPathComponent(project.id.uuidString, isDirectory: true) }
    var workingDirectory: URL { directory(for: project) }

    fileprivate func directory(for project: Project) -> URL {
        if let path = project.folders.first { return URL(fileURLWithPath: path, isDirectory: true) }
        return root.appendingPathComponent(project.id.uuidString, isDirectory: true)
    }

    func send(queued: Bool = false) { conversation.send(queued: queued) }
    func cancelQueued(_ id: UUID) { conversation.cancelQueued(id) }
    func ask(_ params: Object, id: AnyHashable, reply: @escaping (Object) -> Void) {
        conversation.ask(params, id: id, reply: reply)
    }
    func answer(_ item: CLIQuestion, text: String?) { conversation.answer(item, text: text) }
    func clearQuestions(_ id: AnyHashable? = nil) { conversation.clearQuestions(id) }

    func checkLogin() {
        guard !loginBusy && !anyRunning else { return }
        status = "正在检查登录状态"
        launch(["login", "status"], cwd: root) { [weak self] code, detail in
            guard let self = self else { return }
            self.signedIn = code == 0
            self.status = "登录 · ChatGPT 或 API Key"
            if self.signedIn {
                self.refreshModels()
                self.status = detail.localizedCaseInsensitiveContains("API key") ? "API Key 已配置" : "ChatGPT 已登录"
            }
            if code == 127 { self.notice = "未找到 Codex CLI，请检查安装路径。" }
        }
    }

    func login(apiKey: String? = nil) {
        guard !loginBusy && !anyRunning else { return }
        if let key = apiKey, key.isEmpty || key.contains(where: { $0.isWhitespace }) {
            notice = "请输入有效的 API Key。"
            return
        }
        notice = ""
        status = apiKey == nil ? "请在浏览器完成登录" : "正在配置 API Key"
        let args = apiKey == nil ? ["login"] : ["login", "--with-api-key"]
        launch(args, cwd: root, secret: apiKey) { [weak self] code, _ in
            guard let self = self else { return }
            if code != 0 && !self.cancelled { self.notice = "登录失败，请检查 Codex CLI 配置后重试。" }
            self.checkLogin()
        }
    }

    func cancelLogin() {
        cancelled = true
        if let task = task, task.isRunning { task.terminate() }
        loginBusy = false
    }

    func stop(continueQueue: Bool = false) {
        conversations[chat.id]?.stop(continueQueue: continueQueue)
        cancelled = true
        if let task = task, task.isRunning { task.terminate() }
    }

    func stopAll() {
        for conversation in conversations.values { conversation.stop() }
        cancelLogin()
    }

    private func launch(_ args: [String], cwd: URL, secret: String? = nil, finish: @escaping (Int32, String) -> Void) {
        let process = Process()
        Engine.configureCLI(process, arguments: args, directory: cwd)
        let output = Pipe()
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        do { try process.run() }
        catch { notice = error.localizedDescription; status = "启动失败"; return }
        task = process
        loginBusy = true
        cancelled = false
        DispatchQueue.global().async {
            defer { try? input.fileHandleForWriting.close() }
            if let secret = secret {
                input.fileHandleForWriting.write(Data((secret + "\n").utf8))
            }
        }
        DispatchQueue.global().async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let detail = String(decoding: data.suffix(2000), as: UTF8.self)
            DispatchQueue.main.async {
                self.task = nil
                self.loginBusy = false
                finish(process.terminationStatus, detail)
            }
        }
    }

    func append(_ role: String, _ text: String) {
        chat.entries.append(Entry(role: role, text: text))
    }
}
