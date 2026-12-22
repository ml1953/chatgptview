import Foundation

protocol ConversationSession: AnyObject {
    var stopping: Bool { get }
    func submit(_ id: UUID, chat: Chat, queued: Bool)
    func cancelQueued(_ id: UUID)
    func stop()
}

// codex exec owns each turn. Resume only the exact thread returned for this chat.
final class CLIExecution: ConversationSession {
    private weak var workspace: Conversation?
    private let directory: URL
    private let project: Project
    private let effort: String
    private var thread: String?
    private var process: Process?
    private var current: UUID?
    private var items: [String: UUID] = [:]
    private var completed = false
    private var failure: String?
    private(set) var stopping = false

    init(workspace: Conversation, directory: URL) {
        self.workspace = workspace
        self.directory = directory
        project = workspace.project
        effort = workspace.selectedEffort
        thread = workspace.chat.thread
    }

    func submit(_ id: UUID, chat: Chat, queued: Bool) {
        run(id: id, prompt: Engine.prompt(project: project, chat: chat,
                                          directory: directory),
            images: chat.attachments.filter(Engine.isImage))
    }

    func cancelQueued(_ id: UUID) {} // Workspace owns the queue.

    func stop() {
        guard !stopping else { return }
        stopping = true
        if let child = process, child.isRunning {
            child.interrupt()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if child.isRunning { child.terminate() }
            }
        }
    }

    private func run(id: UUID, prompt: String, images: [String]) {
        guard let store = workspace else { return }
        current = id
        store.setDelivery(id, "发送中")
        items.removeAll()
        completed = false
        failure = nil
        var args = ["exec", "--json", "--skip-git-repo-check", "--sandbox", project.access.sandbox]
        if project.access == .auto {
            args += ["-c", "sandbox_workspace_write.network_access=\(project.network)"]
            for folder in project.folders.dropFirst() { args += ["--add-dir", folder] }
        }
        if !project.model.isEmpty { args += ["--model", project.model] }
        if !effort.isEmpty { args += ["-c", "model_reasoning_effort=\(effort)"] }
        if let tier = project.serviceTier { args += ["-c", "service_tier=\(tier)"] }
        if let id = thread { args += ["resume", id] }
        for image in images { args += ["--image", image] }
        args += ["--", "-"]

        let child = Process()
        let input = Pipe(), output = Pipe(), errors = Pipe()
        Engine.configureCLI(child, arguments: args, directory: directory)
        child.standardInput = input
        child.standardOutput = output
        child.standardError = errors
        process = child
        do { try child.run() }
        catch {
            current = nil
            store.setDelivery(id, "未发送")
            finish(error.localizedDescription)
            return
        }

        DispatchQueue.global().async {
            Data(prompt.utf8).withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                var offset = 0
                while offset < bytes.count {
                    let n = write(input.fileHandleForWriting.fileDescriptor, base.advanced(by: offset), bytes.count - offset)
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { break }
                    offset += n
                }
            }
            try? input.fileHandleForWriting.close()
        }
        // Drain diagnostics independently so a verbose CLI cannot block the JSON stream.
        DispatchQueue.global().async {
            while !errors.fileHandleForReading.availableData.isEmpty {}
        }
        DispatchQueue.global().async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = output.fileHandleForReading.availableData
                buffer.append(chunk)
                if chunk.isEmpty { buffer.append(10) }
                while let end = buffer.firstIndex(of: 10) {
                    if let event = (try? JSONSerialization.jsonObject(with: buffer.prefix(upTo: end))) as? Object {
                        DispatchQueue.main.async { [weak self] in self?.receive(event) }
                    }
                    buffer.removeSubrange(...end)
                }
                if chunk.isEmpty { break }
            }
            child.waitUntilExit()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if self.stopping {
                    self.finish(nil)
                } else if child.terminationStatus != 0 || !self.completed || self.thread == nil {
                    self.finish(self.failure ?? "Codex CLI 未完成任务（退出码 \(child.terminationStatus)），请检查 CLI 版本、登录和项目配置。")
                } else {
                    self.finish(nil)
                }
            }
        }
    }

    private func finish(_ error: String?) {
        process = nil
        guard let store = workspace else { return }
        if let id = current { store.setDelivery(id, "发送状态未知") }
        if stopping { store.append("系统", "已停止") }
        else if let error = error { store.append("错误", error) }
        store.finished(self, success: error == nil && !stopping)
    }

    private func receive(_ event: Object) {
        guard let store = workspace, let type = event["type"] as? String else { return }
        switch type {
        case "thread.started":
            if let id = event["thread_id"] as? String, !id.isEmpty {
                thread = id
                store.chat.thread = id
                store.save()
            }
        case "turn.started":
            if let id = current { store.setDelivery(id, nil); current = nil }
        case "turn.completed": completed = true
        case "error", "turn.failed":
            failure = (event["error"] as? Object)?["message"] as? String ?? event["message"] as? String
        case "item.started", "item.updated", "item.completed":
            guard let item = event["item"] as? Object, let key = item["id"] as? String else { return }
            let done = type == "item.completed"
            let failed = item["status"] as? String == "failed"
            let role: String, text: String
            switch item["type"] as? String {
            case "agent_message":
                role = item["phase"] as? String == "commentary" ? "进度" : "Codex"
                text = item["text"] as? String ?? ""
            case "command_execution":
                let code = item["exit_code"] as? Int
                role = done ? (code.map { "命令 · 退出码 \($0)" } ?? (failed ? "命令失败" : "命令")) : "执行中"
                text = (item["command"] as? String ?? "") + "\n" + (item["aggregated_output"] as? String ?? "").suffix(16000)
            case "file_change":
                role = done ? (failed ? "文件修改失败" : "文件变更") : "准备修改"
                text = (item["changes"] as? [Object] ?? []).compactMap { $0["path"] as? String }.joined(separator: "\n")
            default: return
            }
            let entry = Entry(id: items[key] ?? UUID(), role: role, text: text, workingDirectory: directory.path)
            if let index = store.chat.entries.lastIndex(where: { $0.id == entry.id }) {
                store.chat.entries[index] = entry
            } else {
                items[key] = entry.id
                store.chat.entries.append(entry)
            }
        default: break
        }
    }
}
