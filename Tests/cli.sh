#!/bin/bash
# Offline integration check. Only the temporary build uses the simulated CLI.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed 's|process.executableURL = URL(fileURLWithPath: "/usr/bin/env")|process.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])|' Workspace.swift > "$work/Workspace.swift"
cat > "$work/mock" <<'MOCK'
#!/bin/bash
set -eu
test "$1" = codex
shift
if [[ "$1" = app-server ]]; then
    read -r line
    echo '{"id":1,"result":{}}'
    read -r line
    read -r line
    if [[ "$line" == *danger-full-access* ]]; then
        [[ "$line" == *never* ]] || exit 4
    else
        [[ "$line" = *on-request* && "$line" = *workspace-write* ]] || exit 4
    fi
    echo '{"id":2,"result":{"thread":{"id":"mock"}}}'
    read -r line
    if [[ "$line" == *dangerFullAccess* ]]; then
        [[ "$line" = *turn*start* ]] || exit 5
    else
        [[ "$line" = *turn*start* && "$line" = *on-request* ]] || exit 5
    fi
    echo '{"id":11,"result":{"turn":{"id":"turn"}}}'
    if [[ "$line" == *approval-test* ]]; then
        echo '{"id":90,"method":"item/fileChange/requestApproval","params":{"reason":"撤回测试"}}'
        echo '{"method":"serverRequest/resolved","params":{"requestId":90}}'
        echo '{"id":91,"method":"item/commandExecution/requestApproval","params":{"command":"example-command","cwd":"/tmp","reason":"测试审批"}}'
        echo '{"id":92,"method":"item/permissions/requestApproval","params":{"permissions":{"network":{"enabled":true}}}}'
        read -r reply
        [[ "$reply" == *91* && "$reply" == *decline* ]] || exit 21
        read -r reply
        [[ "$reply" == *92* && "$reply" == *network* && "$reply" == *turn* ]] || exit 22
        echo '{"method":"item/started","params":{"item":{"id":"edit","type":"fileChange","changes":[{"path":"sample.swift"}]}}}'
        echo '{"id":93,"method":"item/fileChange/requestApproval","params":{"itemId":"edit"}}'
        read -r reply
        [[ "$reply" == *93* && "$reply" == *accept* ]] || exit 23
    elif [[ "$line" == *steer-test* ]]; then
        read -r steer
        [[ "$steer" == *steer* && "$steer" == *supplement* ]] || exit 15
        echo '{"id":12,"result":{}}'
        sleep 0.2
    elif [[ "$line" != *auto-test* ]]; then
        echo '{"id":88,"method":"item/tool/requestUserInput","params":{"questions":[{"id":"style","header":"风格","question":"画面风格","options":[{"label":"水墨","description":"淡彩"}]},{"id":"title","header":"片名","question":"片名"}]}}'
        read -r reply
        [[ "$reply" == *水墨* && "$reply" == *山河* && "$reply" == *88* ]] || exit 12
    fi
    echo '{"method":"item/completed","params":{"item":{"id":"a","type":"agentMessage","text":"ok"}}}'
    echo '{"method":"turn/completed","params":{"turn":{"id":"turn","status":"completed"}}}'
    read -r line || exit 0
else
    [[ "$1" = exec && "$2" = --json ]] || exit 6
    text=$(cat)
    [[ "$text" == *"expect $5"* ]] || exit 7
    if [[ "$text" != *"expect read-only"* ]]; then
        [[ "$text" == *"最终交付物默认保存在项目文件夹："* ]] || exit 13
        [[ "$text" == *"临时文件、下载依赖和缓存放在临时目录或应用数据目录。"* ]] || exit 14
    fi
    if [[ "$text" == *slow* ]]; then sleep 1; fi
    if [[ "$text" == *followup* ]]; then
        [[ "$*" == *"resume mock"* ]] || exit 8
    fi
    echo '{"type":"thread.started","thread_id":"mock"}'
    echo '{"type":"turn.started"}'
    echo '{"type":"item.started","item":{"id":"0","type":"command_execution","command":"test"}}'
    echo '{"type":"item.completed","item":{"id":"0","type":"command_execution","command":"test","exit_code":0}}'
    echo '{"type":"item.completed","item":{"id":"1","type":"agent_message","text":"ok"}}'
    echo '{"type":"turn.completed"}'
fi
MOCK
chmod +x "$work/mock"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
signal(SIGPIPE, SIG_IGN)
let store = Workspace(root: URL(fileURLWithPath: CommandLine.arguments[2]))
store.signedIn = true
precondition(store.project.access == .ask)
func pump() {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    if let question = store.question {
        store.answer(question, text: question.options.first?.label ?? "山河")
    }
}
for (mode, sandbox) in [(Access.readOnly,"read-only"), (.auto,"workspace-write"), (.full,"danger-full-access"), (.ask,"workspace-write")] {
    store.newChat()
    store.project.access = mode
    store.chat.draft = (mode == .auto ? "auto-test " : mode == .full ? "steer-test " : "") + "expect " + sandbox
    store.send()
    if mode == .full {
        store.chat.draft = "supplement"
        store.send()
    } else if mode != .ask {
        store.chat.draft = (mode == .auto ? "auto-test " : "") + "followup expect " + sandbox
        store.send(queued:true)
    }
    let deadline = Date().addingTimeInterval(10)
    while store.running && Date() < deadline { pump() }
    precondition(!store.running && store.chat.thread == "mock", mode.rawValue)
    precondition(store.chat.entries.filter { $0.role == "Codex" && $0.text == "ok" }.count == (mode == .ask || mode == .full ? 1 : 2), mode.rawValue)
    precondition(!store.chat.entries.contains { $0.role == "执行中" || $0.role == "错误" })
    print(mode.rawValue, "OK")
}
for (from, to) in [(Access.auto, Access.readOnly), (.ask, .auto), (.auto, .ask), (.full, .readOnly)] {
    store.newChat()
    store.changeAccess(from)
    store.chat.draft = "expect " + from.sandbox
    store.send()
    store.chat.draft = "followup expect " + to.sandbox
    store.send(queued: true)
    store.changeAccess(to)
    precondition(store.activeAccess == from && store.permissionPending && !store.canSteer)
    store.chat.draft = "cancel this"
    store.send()
    let cancelled = store.chat.entries.last!.id
    store.cancelQueued(cancelled)
    let deadline = Date().addingTimeInterval(10)
    while store.running && Date() < deadline { pump() }
    precondition(!store.running && !store.permissionPending && store.project.access == to)
    precondition(store.chat.entries.filter { $0.role == "Codex" && $0.text == "ok" }.count == 2)
    precondition(store.chat.entries.contains { $0.id == cancelled && $0.delivery == "已取消" })
    print(from.rawValue, "->", to.rawValue, "OK")
}
// In auto mode a second message supplements the active turn instead of queueing.
store.newChat()
store.changeAccess(.auto)
store.project.instructions = "steer-test"
store.chat.draft = "steer-test expect workspace-write"
store.send()
precondition(store.canSteer)
store.chat.draft = "supplement"
store.send()
var steerDeadline = Date().addingTimeInterval(10)
while store.running && Date() < steerDeadline { pump() }
precondition(!store.running)
precondition(store.chat.entries.contains { $0.role == "你" && $0.text == "supplement" && $0.delivery == "已追加" })
print("Auto steer OK")

store.ask(["questions": [["id":"q", "question":"取消"]]], id: "old") { _ in fatalError("stale response") }
let old = store.question!
store.clearQuestions("old")
store.answer(old, text: "ignore")
precondition(store.question == nil)
print("Questions OK")

// Leave project A waiting for input while project B runs and drains its queue.
store.create("后台交互项目")
let projectA = store.project.id
let chatA = store.chat.id
store.chat.draft = "expect workspace-write"
store.send()
var deadline = Date().addingTimeInterval(10)
while store.question == nil && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.02))
}
precondition(store.question != nil)
precondition(store.startedAt != nil && store.progress == "等待你的回答")
let questionA = store.question!.id
precondition(store.waiting(chat: chatA) && store.waitingChat(in: store.project) == store.library.chatIndex)
store.newChat()
precondition(!store.running && store.question == nil && store.isRunning(project: projectA))
store.chat.draft = "保留的草稿"
store.create("并发执行项目")
let projectB = store.project.id
let chatB = store.chat.id
store.changeAccess(.auto)
store.project.instructions = "auto-test"
precondition(!store.project.usesExec && store.project.access.canRequestApproval)
store.chat.draft = "expect workspace-write"
store.send()
store.chat.draft = "followup expect workspace-write"
store.send(queued: true)
precondition(store.isRunning(project: projectA) && store.isRunning(project: projectB))
let indexA = store.library.projects.firstIndex { $0.id == projectA }!
let indexB = store.library.projects.firstIndex { $0.id == projectB }!
store.select(indexA)
precondition(!store.running && !store.busy && store.anyRunning && store.question == nil)
deadline = Date().addingTimeInterval(10)
while store.isRunning(project: projectB) && Date() < deadline { pump() }
precondition(store.library.projects[indexB].chats[0].unread == true && store.attentionCount == 2)
store.select(indexB)
precondition(!store.running && !store.isRunning(project: projectB))
precondition(store.chat.unread != true)
precondition(store.chat.id == chatB && store.chat.entries.filter { $0.role == "Codex" }.count == 2)
precondition(store.isRunning(chat: chatA) && store.question == nil)

// Stopping B cancels B's queued input while A keeps its pending question.
store.chat.draft = "slow expect workspace-write"
store.send()
store.chat.draft = "followup expect workspace-write"
store.send(queued: true)
let pendingB = store.chat.entries.last!.id
store.stop()
deadline = Date().addingTimeInterval(10)
while store.running && Date() < deadline { pump() }
precondition(!store.running && store.isRunning(chat: chatA))
precondition(store.chat.entries.contains { $0.id == pendingB && $0.delivery == "未发送" })

store.select(indexA)
precondition(store.chat.draft == "保留的草稿" && !store.running)
let chatIndexA = store.project.chats.firstIndex { $0.id == chatA }!
store.select(indexA, chat: chatIndexA)
precondition(store.running && store.question?.id == questionA)
while let question = store.question {
    store.answer(question, text: question.options.first?.label ?? "山河")
}
store.select(indexB)
deadline = Date().addingTimeInterval(10)
while store.isRunning(chat: chatA) && Date() < deadline { pump() }
store.select(indexA, chat: chatIndexA)
precondition(!store.anyRunning && store.question == nil)
precondition(store.chat.id == chatA && store.chat.entries.filter { $0.role == "Codex" }.count == 1)
precondition(!store.chat.entries.contains { $0.role == "错误" })
print("Concurrent projects, background questions, queue isolation and stop isolation OK")
store.select(indexB)
store.select(indexA)
precondition(store.chat.id == chatA && !store.waiting(chat: chatA))
store.select(indexB)
store.chat.draft = "slow expect workspace-write"
store.send()
store.chat.draft = "first expect workspace-write"
store.send(queued: true)
let first = store.chat.entries.last!.id
store.chat.draft = "second expect workspace-write"
store.send(queued: true)
let second = store.chat.entries.last!.id
store.moveEarlier(second)
precondition(store.queuedIDs == [second, first])
store.recover(first)
precondition(store.chat.draft == "first expect workspace-write" && store.queuedIDs == [second])
store.stop(continueQueue: true)
deadline = Date().addingTimeInterval(10)
while store.running && Date() < deadline { pump() }
precondition(!store.running && store.queuedIDs.isEmpty)
precondition(store.chat.entries.contains { $0.id == second && $0.delivery == nil })
store.recover(pendingB)
precondition(store.chat.draft == "first expect workspace-write")
store.chat.draft = ""
store.recover(pendingB, resend: true)
deadline = Date().addingTimeInterval(10)
while store.running && Date() < deadline { pump() }
precondition(store.chat.entries.last?.role == "Codex")
let file = URL(fileURLWithPath: CommandLine.arguments[1])
store.attach([file, file])
precondition(store.chat.attachments.count == 1)
let message = Entry.outgoing("saved", files: store.chat.attachments)
store.chat.entries.append(message)
store.chat.attachments = []
store.flush()
let reopened = Workspace(root: URL(fileURLWithPath: CommandLine.arguments[2]))
reopened.select(indexA)
precondition(reopened.chat.id == chatA)
reopened.select(indexB)
precondition(reopened.chat.entries.last?.delivery == "未发送")
reopened.recover(message.id)
precondition(reopened.chat.draft == "saved" && reopened.chat.attachments == [file.resolvingSymlinksInPath().path])
let libraryRoot = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("sidebar")
let desk = Workspace(root: libraryRoot)
let original = desk.chat.id
desk.newChat()
precondition(desk.chat.id == original)
desk.chat.draft = "草稿"
desk.newChat()
let newest = desk.chat.id
precondition(newest != original && desk.project.chats.count == 2)
desk.updateChat(original) { $0.customTitle = "客户项目"; $0.pinned = true }
precondition(desk.project.recentChats.first?.id == original)
desk.chat.entries = [Entry(role: "你", text: "Swift UI"), Entry(role: "Codex", text: "关于 SWIFT 的说明")]
desk.create("另一个项目")
desk.chat.entries = [Entry(role: "你", text: "Swift 测试")]
precondition(desk.library.matches("swift").count == 3)
let local = desk.library.matches("swift", only: newest)
precondition(local.count == 2 && local.first?.snippet.contains("SWIFT") == true)
precondition(desk.library.matches("客户").first?.chatID == original)
precondition(desk.library.matches("不存在").isEmpty)
desk.flush()
let restored = Workspace(root: libraryRoot)
restored.select(0)
precondition(restored.project.recentChats.first?.title == "客户项目")
restored.updateChat(original) { $0.pinned = false }
precondition(restored.project.recentChats.first?.id == newest)
restored.updateChat(original) { $0.lastActivity = Date().addingTimeInterval(1) }
precondition(restored.project.recentChats.first?.id == original && restored.chat.id == newest)
let oldMessage = Entry(role: "你", text: "原内容", originalDraft: "原内容", originalFiles: [file.path])
restored.chat.entries.append(oldMessage)
restored.chat.draft = "已有草稿"
restored.recover(oldMessage.id)
precondition(restored.chat.draft == "已有草稿")
restored.chat.draft = ""
restored.recover(oldMessage.id)
precondition(restored.chat.draft == "原内容" && restored.chat.attachments == [file.path])
precondition(restored.chat.entries.last?.id == oldMessage.id && !restored.running)
precondition(store.startedAt == nil && store.chat.entries.contains { $0.outcome == "已完成" && $0.elapsed != nil })
print("Task status, elapsed time and edit as new message OK")
print("Scoped search, excerpts, pinned titles, recency, draft preservation and unread status OK")
print("Queue order, edit, stop and continue, retry, draft protection, attachment recovery and project selection OK")
let folder = libraryRoot.appendingPathComponent("archive")
let inbox = Workspace(root: folder)
inbox.signedIn = true
let savedChat = inbox.chat.id
inbox.chat.entries.append(Entry(role: "你", text: "归档搜索"))
inbox.chat.pinned = true
inbox.chat.draft = "保留草稿"
inbox.chat.attachments = [file.path]
inbox.setArchived(savedChat, true)
precondition(inbox.chat.id != savedChat && inbox.project.chats.count == 2)
inbox.newChat()
precondition(inbox.project.chats.count == 2)
inbox.flush()
let another = Workspace(root: folder)
let archived = another.project.chats.first { $0.id == savedChat }!
precondition(archived.archived == true && archived.pinned == true && archived.draft == "保留草稿")
precondition(archived.attachments == [file.path] && another.library.matches("归档搜索").first?.chatID == savedChat)
inbox.setArchived(savedChat, false)
precondition(inbox.project.chats.first { $0.id == savedChat }!.archived == false)
inbox.setArchived(savedChat, true)
inbox.select(0, chat: inbox.project.chats.firstIndex { $0.id == savedChat }!)
inbox.chat.draft = "approval-test"
inbox.send()
precondition(inbox.chat.archived != true && inbox.running)
inbox.setArchived(savedChat, true)
precondition(inbox.chat.id == savedChat && inbox.chat.archived != true)
func waitForApproval(_ key: Int) {
    let limit = Date().addingTimeInterval(5)
    while inbox.approval?.requestID != AnyHashable(key) && Date() < limit { pump() }
    precondition(inbox.approval?.requestID == AnyHashable(key))
}
waitForApproval(91)
let command = inbox.approval!
precondition(command.details.contains("example-command") && command.allowTitle == "允许一次")
precondition(inbox.progress == "等待你的审批" && inbox.attentionCount == 1)
inbox.create("隔离项目")
precondition(inbox.approval == nil && inbox.awaitingApproval(savedChat))
inbox.decide(command, allow: true)
inbox.select(0)
precondition(inbox.approval?.id == command.id)
inbox.decide(command, allow: false)
waitForApproval(92)
inbox.decide(command, allow: true)
let permission = inbox.approval!
precondition(permission.allowTitle == "允许本轮" && permission.details.contains("network"))
inbox.decide(permission, allow: true)
waitForApproval(93)
let edit = inbox.approval!
precondition(edit.details.contains("sample.swift"))
inbox.decide(edit, allow: true)
deadline = Date().addingTimeInterval(5)
while inbox.running && Date() < deadline { pump() }
precondition(!inbox.running && inbox.approval == nil && inbox.chat.entries.last?.role == "Codex")
inbox.chat.draft = "approval-test"
inbox.send()
waitForApproval(91)
let stale = inbox.approval!
inbox.stop()
inbox.decide(stale, allow: true)
precondition(inbox.approval == nil)
deadline = Date().addingTimeInterval(5)
while inbox.running && Date() < deadline { pump() }
precondition(!inbox.running && inbox.approval == nil)
print("Archive recovery, approval scope, cancellation, queue and isolation OK")
store.flush()
SWIFT
swiftc -module-cache-path "$TMPDIR/ChatGptViewModules" "$work/Workspace.swift" Session.swift Questions.swift CLIExecution.swift "$work/main.swift" -o "$work/check"
"$work/check" "$work/mock" "$work/project"
