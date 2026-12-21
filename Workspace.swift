import AppKit
import Combine

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String
    var text: String
    var delivery: String?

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
    var title: String {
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
    var effort = "medium"
    var serviceTier: String?
    var access = Access.readOnly
    var network = false
    var chats = [Chat()]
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

struct Library: Codable {
    var projects = [Project(name: "我的项目")]
    var projectIndex = 0
    var chatIndex = 0
}

struct Engine {
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let versions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nvm/versions/node")
        let nodes = (try? FileManager.default.contentsOfDirectory(atPath: versions.path)) ?? []
        let paths = nodes.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { versions.appendingPathComponent($0 + "/bin").path }
        env["PATH"] = (paths + ["/usr/local/bin", "/opt/homebrew/bin", env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }

    static func isImage(_ path: String) -> Bool {
        ["png", "jpg", "jpeg", "webp"].contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    static func prompt(project: Project, chat: Chat) -> String {
        var parts = ["项目：\(project.name)", project.instructions]
        if !project.folders.isEmpty { parts.append("项目目录：\n" + project.folders.joined(separator: "\n")) }
        let files = chat.attachments.filter { !isImage($0) }
        if !files.isEmpty { parts.append("请按任务需要读取以下本地文件：\n" + files.joined(separator: "\n")) }
        return (parts + [chat.draft]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

final class Workspace: ObservableObject {
    @Published var library = Library()
    @Published var busy = false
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

    var selectedEffort: String {
        guard let model = selectedModelInfo else { return project.effort }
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
    private let disk = DispatchQueue(label: "chatdesk.projects", qos: .utility)
    private var saveJob: DispatchWorkItem?
    private var loadFailed = false
    private var session: Session?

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

    private func scheduleSave() {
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

    func select(_ index: Int, chat: Int = 0) {
        guard !busy else { return }
        var next = library
        next.projectIndex = index
        next.chatIndex = chat
        library = next
        scheduleSave()
    }

    func create(_ name: String) {
        library.projects.append(Project(name: name))
        select(library.projects.count - 1)
    }

    func newChat() {
        project.chats.insert(Chat(), at: 0)
        select(library.projectIndex)
    }

    func remove(project removingProject: Bool) {
        let alert = NSAlert()
        alert.messageText = removingProject ? "移除项目及本地对话记录？" : "移除此对话的本地记录？"
        alert.informativeText = "关联的文件夹和 Codex 会话将保留。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "移除")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        var next = library
        if removingProject {
            next.projects.remove(at: next.projectIndex)
            if next.projects.isEmpty { next = Library() }
            next.projectIndex = 0
        } else {
            next.projects[next.projectIndex].chats.remove(at: next.chatIndex)
            if next.projects[next.projectIndex].chats.isEmpty { next.projects[next.projectIndex].chats = [Chat()] }
        }
        next.chatIndex = 0
        library = next
        save()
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

    var running: Bool { session != nil }

    func send(queued: Bool = false) {
        guard !busy || running, !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard signedIn else { return }
        let directory = root.appendingPathComponent(project.id.uuidString)
        do {
            if project.folders.isEmpty { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
            for path in project.folders + chat.attachments where !FileManager.default.isReadableFile(atPath: path) {
                notice = "无法访问 \(path)，请重新选择。"
                return
            }
        } catch { notice = error.localizedDescription; return }
        let cwd = project.folders.first.map { URL(fileURLWithPath: $0) } ?? directory
        if session == nil {
            let next = Session(workspace: self, directory: cwd)
            do { try next.start() }
            catch { notice = error.localizedDescription; return }
            session = next
            busy = true
        }
        guard let active = session, !active.stopping else { return }
        let entry = Entry(role: "你", text: ([chat.draft] + chat.attachments.map { "📎 " + $0 }).joined(separator: "\n"), delivery: "排队中")
        chat.entries.append(entry)
        active.submit(entry.id, chat: chat, queued: queued)
        chat.draft = ""
        chat.attachments = []
        save()
    }

    func setDelivery(_ id: UUID, _ value: String?) {
        if let index = chat.entries.lastIndex(where: { $0.id == id }) {
            chat.entries[index].delivery = value
        }
    }

    func cancelQueued(_ id: UUID) {
        session?.cancelQueued(id)
    }

    func finished(_ sender: Session) {
        guard session === sender else { return }
        session = nil
        busy = false
        save()
    }

    func checkLogin() {
        guard !busy else { return }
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
        guard !busy else { return }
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

    func stop() {
        session?.stop()
        cancelled = true
        if let task = task, task.isRunning { task.terminate() }
    }

    private func launch(_ args: [String], cwd: URL, secret: String? = nil, finish: @escaping (Int32, String) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.environment = Engine.environment
        process.arguments = ["codex"] + args
        process.currentDirectoryURL = cwd
        let output = Pipe()
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        do { try process.run() }
        catch { notice = error.localizedDescription; status = "启动失败"; return }
        task = process
        busy = true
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
                self.busy = false
                finish(process.terminationStatus, detail)
            }
        }
    }

    func append(_ role: String, _ text: String) {
        chat.entries.append(Entry(role: role, text: text))
    }
}
