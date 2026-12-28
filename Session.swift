import AppKit

typealias Object = [String: Any]

enum Access: String, Codable, CaseIterable {
    case readOnly = "只读"
    case ask = "按需审批"
    case auto = "项目内自动"
    case full = "完全访问"

    var canRequestApproval: Bool { self == .auto || self == .ask }

    var sandbox: String {
        switch self {
        case .readOnly: return "read-only"
        case .ask, .auto: return "workspace-write"
        case .full: return "danger-full-access"
        }
    }

    var explanation: String {
        switch self {
        case .readOnly: return "允许读取和运行只读命令，禁止写入。"
        case .ask: return "可在项目内制作文件。需要额外权限时会询问你。"
        case .auto: return "项目内操作自动执行，需要额外权限时在对话中询问。运行期间新消息默认补充到当前任务，也可选择排队。"
        case .full: return "命令可访问当前用户的文件和网络，无需审批。运行期间新消息默认补充到当前任务。"
        }
    }

    func policy(_ project: Project) -> Object {
        switch self {
        case .readOnly: return ["type": "readOnly", "networkAccess": project.network]
        case .full: return ["type": "dangerFullAccess"]
        case .auto, .ask:
            return ["type": "workspaceWrite", "networkAccess": project.network,
                    "writableRoots": project.folders]
        }
    }
}

final class CodexServer {
    static let clientVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private let process = Process()
    private let input = Pipe()
    private let writer = DispatchQueue(label: "chatgptview.requests")
    private var failure: ((String) -> Void)?

    func start(in directory: URL, receive: @escaping (Object) -> Void, failure: @escaping (String) -> Void) throws {
        self.failure = failure
        let output = Pipe()
        Engine.configureCLI(process, arguments: ["app-server"], directory: directory)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().async {
            var buffer = Data()
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer.prefix(upTo: end)
                    if let event = (try? JSONSerialization.jsonObject(with: line)) as? Object {
                        DispatchQueue.main.async { receive(event) }
                    }
                    buffer.removeSubrange(...end)
                }
            }
            self.process.waitUntilExit()
            DispatchQueue.main.async { failure("Codex 进程提前退出，请检查登录和 CLI 配置。") }
        }
        send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "ChatGptView", "version": Self.clientVersion], "capabilities": ["experimentalApi": true, "requiredHumanApproval": true]]])
    }

    func send(_ message: Object) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        writer.async {
            self.input.fileHandleForWriting.write(data + Data([10]))
        }
    }

    func close() {
        failure = nil
        writer.async { try? self.input.fileHandleForWriting.close() }
        if process.isRunning { process.terminate() }
    }
}

// Interactive approvals require a bidirectional CLI channel.
final class InteractiveCLI: ConversationSession {
    private weak var workspace: Conversation?
    private let project: Project
    private let model: String
    private let effort: String
    private let previousThread: String?
    private let directory: URL
    private let server = CodexServer()
    private struct Submission {
        let id: UUID
        let items: [Object]
        let draft: String
        let attachments: [String]
        var queued: Bool
    }
    private var waiting: [Submission] = []
    private var sending: Submission?
    private var requestID = 10
    private var steering = false
    private(set) var stopping = false
    private var bufferedKey: String?
    private var bufferedText = ""
    private var flushJob: DispatchWorkItem?
    private var ended = false
    private var thread = ""
    private var turn = ""
    private var ids: [String: UUID] = [:]
    private var commentary = Set<String>()
    private var pendingChanges: [String: String] = [:]


    init(workspace: Conversation, directory: URL) {
        self.workspace = workspace
        self.project = workspace.project
        model = workspace.project.model
        effort = workspace.selectedEffort
        previousThread = workspace.chat.thread
        self.directory = directory
    }

    func start() throws {
        try server.start(in: directory, receive: { [weak self] in self?.receive($0) },
                         failure: { [weak self] in self?.finish($0) })
    }

    private func finish(_ error: String? = nil) {
        guard !ended else { return }
        flushText()
        ended = true
        if let pending = sending { workspace?.setDelivery(pending.id, "发送状态未知") }
        for pending in waiting { workspace?.setDelivery(pending.id, "未发送") }
        if let error = error { workspace?.append("错误", error) }
        server.close()
        workspace?.finished(self, success: error == nil && !stopping)
    }

    func stop() {
        guard !ended, !stopping else { return }
        stopping = true
        if turn.isEmpty { workspace?.append("系统", "已停止"); finish(); return }
        server.send(["id": 4, "method": "turn/interrupt", "params": ["threadId": thread, "turnId": turn]])
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finish() }
    }

    private func openThread() {
        server.send(["method": "initialized"])
        var params: Object = ["cwd": directory.path, "sandbox": project.access.sandbox,
                              "approvalPolicy": project.access.canRequestApproval ? "on-request" : "never",
                              "approvalsReviewer": "user"]
        if let id = previousThread { params["threadId"] = id }
        if !model.isEmpty { params["model"] = model }
        if let tier = project.serviceTier { params["serviceTier"] = tier }
        server.send(["id": 2, "method": previousThread == nil ? "thread/start" : "thread/resume", "params": params])
    }

    private func beginTurn(_ result: Object) {
        guard let info = result["thread"] as? Object, let id = info["id"] as? String else {
            finish("无法建立会话"); return
        }
        thread = id
        workspace?.chat.thread = id
        dispatchNext()
    }

    func submit(_ id: UUID, chat: Chat, queued: Bool) {
        var items: [Object] = [["type": "text", "text": Engine.prompt(
            project: project, chat: chat, directory: directory)]]
        for path in chat.attachments where Engine.isImage(path) {
            items.append(["type": "localImage", "path": path])
        }
        waiting.append(Submission(id: id, items: items, draft: chat.draft, attachments: chat.attachments, queued: queued))
        dispatchNext()
    }

    func cancelQueued(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index)
        workspace?.setDelivery(id, "已取消")
    }

    // A turn can complete before the acknowledgement for a steer arrives.
    // Wait for that acknowledgement before deciding whether to start another turn.
    private func dispatchNext() {
        guard !stopping, !ended, !thread.isEmpty, sending == nil else { return }
        if waiting.isEmpty {
            if turn.isEmpty { finish() }
            return
        }
        steering = !turn.isEmpty
        if !steering && requestID > 10 && workspace?.permissionPending == true {
            // A rejected steer must not become a new turn under stale permissions.
            workspace?.requeue(waiting.map { ($0.id, $0.draft, $0.attachments) })
            waiting.removeAll()
            finish()
            return
        }
        guard let index = waiting.firstIndex(where: { !steering || !$0.queued }) else { return }
        let pending = waiting.remove(at: index)
        sending = pending
        requestID += 1
        workspace?.setDelivery(pending.id, "发送中")
        var params: Object = ["threadId": thread, "input": pending.items]
        if steering {
            params["expectedTurnId"] = turn
        } else {
            if !model.isEmpty { params["model"] = model }
            if !effort.isEmpty { params["effort"] = effort }
            if let tier = project.serviceTier { params["serviceTier"] = tier }
            params["cwd"] = directory.path
            params["approvalPolicy"] = project.access.canRequestApproval ? "on-request" : "never"
            params["sandboxPolicy"] = project.access.policy(project)
        }
        server.send(["id": requestID, "method": steering ? "turn/steer" : "turn/start", "params": params])
    }

    private func acknowledge(_ event: Object, pending: Submission) {
        sending = nil
        if let error = event["error"] as? Object {
            if steering && !stopping {
                var retry = pending
                retry.queued = true
                waiting.insert(retry, at: 0)
                workspace?.setDelivery(pending.id, "排队中")
                dispatchNext()
            } else {
                workspace?.setDelivery(pending.id, "未发送")
                finish(error["message"] as? String ?? "请求失败")
            }
            return
        }
        if !steering {
            guard let result = event["result"] as? Object, let info = result["turn"] as? Object,
                  let id = info["id"] as? String else {
                workspace?.setDelivery(pending.id, "发送状态未知")
                finish("未收到任务编号")
                return
            }
            turn = id
            ids.removeAll()
            commentary.removeAll()
            pendingChanges.removeAll()
        }
        workspace?.setDelivery(pending.id, steering ? "已追加" : nil)
        dispatchNext()
    }

    private func approve(_ method: String, _ params: Object, _ id: Any) {
        let permissions = params["permissions"] as? Object ?? [:]
        let isGrant = method == "item/permissions/requestApproval"
        guard isGrant || method == "item/commandExecution/requestApproval" || method == "item/fileChange/requestApproval" else {
            workspace?.notice = "当前版本暂不支持此工具请求（\(method)），已告知 Codex。"
            server.send(["id": id, "error": ["code": -32601, "message": "Unsupported request"]]); return
        }
        let respond: (Bool) -> Void = { [weak self] allowed in
            guard let self = self, !self.ended else { return }
            let accept = allowed && !self.stopping && self.project.access.canRequestApproval
            let response: Object = isGrant ? ["permissions": accept ? permissions : [:], "scope": "turn"]
                                           : ["decision": accept ? "accept" : "decline"]
            self.server.send(["id": id, "result": response])
        }
        guard project.access.canRequestApproval, !stopping, let owner = workspace,
              let key = id as? AnyHashable else { respond(false); return }

        let command = method == "item/commandExecution/requestApproval"
        let title = isGrant ? "额外权限申请" : (command ? "执行命令" : "修改文件")
        var lines = [String]()
        for (field, label) in [("reason", "原因"), ("cwd", "工作目录"), ("command", "命令"), ("grantRoot", "授权目录")] {
            if let value = params[field] as? String, !value.isEmpty { lines.append(label + "\n" + value) }
        }
        if let paths = pendingChanges[params["itemId"] as? String ?? ""], !paths.isEmpty {
            lines.append("涉及文件\n" + paths)
        }
        for (field, label) in [("networkApprovalContext","网络访问"), ("additionalPermissions","附加权限"), ("permissions","请求权限")] {
            guard let value = params[field], !(value is NSNull) else { continue }
            let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
            let detail = data.flatMap { String(data: $0, encoding: .utf8) } ?? String(describing: value)
            lines.append(label + "\n" + detail)
        }
        owner.approvals.append(CLIApproval(requestID: key, project: project.name, title: title,
            details: lines.isEmpty ? "未提供操作详情，请谨慎确认。" : lines.joined(separator: "\n\n"),
            allowTitle: isGrant ? "允许本轮" : "允许一次", reply: respond))
    }

    private func update(_ key: String, role: String, text: String, delta: Bool = false) {
        guard let store = workspace else { return }
        if let id = ids[key], let index = store.chat.entries.lastIndex(where: { $0.id == id }) {
            let previous = delta ? store.chat.entries[index].text : ""
            store.chat.entries[index] = Entry(id: id, role: role, text: previous + text, workingDirectory: directory.path)
        } else {
            let entry = Entry(role: role, text: text, workingDirectory: directory.path)
            ids[key] = entry.id
            store.chat.entries.append(entry)
        }
    }

    private func flushText() {
        guard let key = bufferedKey else { return }
        flushJob?.cancel()
        flushJob = nil
        update(key, role: commentary.contains(key) ? "进度" : "Codex", text: bufferedText, delta: true)
        bufferedText = ""
        bufferedKey = nil
    }

    func receive(_ event: Object) {
        guard !ended else { return }
        let params = event["params"] as? Object ?? [:]
        if event["method"] as? String == "item/agentMessage/delta",
           let key = params["itemId"] as? String, let delta = params["delta"] as? String {
            if bufferedKey != key { flushText() }
            bufferedKey = key
            bufferedText += delta
            if flushJob == nil {
                let job = DispatchWorkItem { [weak self] in self?.flushText() }
                flushJob = job
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: job)
            }
            return
        }
        flushText()
        if event["method"] as? String == "serverRequest/resolved", let id = params["requestId"] as? AnyHashable {
            workspace?.approvals.removeAll { $0.requestID == id }
            workspace?.clearQuestions(id)
            return
        }
        if let method = event["method"] as? String, let id = event["id"] {
            if method == "item/tool/requestUserInput", let key = id as? AnyHashable {
                workspace?.ask(params, id: key) { [weak self] result in
                    guard let self = self, !self.ended else { return }
                    self.server.send(["id": id, "result": result])
                }
            } else {
                approve(method, params, id)
            }
            return
        }
        if event["id"] as? Int == requestID, let pending = sending {
            acknowledge(event, pending: pending)
            return
        }
        if let error = event["error"] as? Object { finish(error["message"] as? String ?? "请求失败"); return }
        if let result = event["result"] as? Object {
            switch event["id"] as? Int {
            case 1: openThread()
            case 2: beginTurn(result)
            default: break
            }
            return
        }
        let method = event["method"] as? String ?? ""
        if method == "turn/completed", let info = params["turn"] as? Object {
            if let id = info["id"] as? String, id != turn { return }
            workspace?.approvals.removeAll()
            if stopping || info["status"] as? String == "interrupted" {
                stopping = true
                workspace?.append("系统", "已停止")
                finish()
            } else if let error = info["error"] as? Object {
                finish(error["message"] as? String ?? "任务失败")
            } else if info["status"] as? String == "completed" {
                turn = ""
                dispatchNext()
            } else {
                finish("任务未完成")
            }
            return
        }
        guard method == "item/started" || method == "item/completed",
              let item = params["item"] as? Object, let key = item["id"] as? String else { return }
        let done = method == "item/completed"
        let status = item["status"] as? String
        let failed = status == "failed" || status == "declined"
        switch item["type"] as? String {
        case "agentMessage":
            if let phase = item["phase"] as? String {
                if phase == "commentary" { commentary.insert(key) }
                else { commentary.remove(key) }
            }
            if done, let text = item["text"] as? String {
                update(key, role: commentary.contains(key) ? "进度" : "Codex", text: text)
            }
        case "commandExecution":
            let output = item["aggregatedOutput"] as? String ?? ""
            let code = (item["exitCode"] as? Int).map { " · 退出码 \($0)" } ?? ""
            let label = failed && code.isEmpty ? "命令失败" : "命令" + code
            update(key, role: done ? label : "执行中", text: (item["command"] as? String ?? "") + "\n" + output.suffix(16000))
        case "fileChange":
            let changes = item["changes"] as? [Object] ?? []
            let paths = changes.compactMap { $0["path"] as? String }.joined(separator: "\n")
            pendingChanges[key] = paths
            let label = failed ? "文件修改失败" : "文件变更"
            update(key, role: done ? label : "准备修改", text: paths)
        default: break
        }
    }
}
