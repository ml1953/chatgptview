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
    [[ "$line" = *on-request* && "$line" = *workspace-write* ]] || exit 4
    echo '{"id":2,"result":{"thread":{"id":"mock"}}}'
    read -r line
    [[ "$line" = *turn*start* && "$line" = *on-request* ]] || exit 5
    echo '{"id":11,"result":{"turn":{"id":"turn"}}}'
    echo '{"id":88,"method":"item/tool/requestUserInput","params":{"questions":[{"id":"style","header":"风格","question":"画面风格","options":[{"label":"水墨","description":"淡彩"}]},{"id":"title","header":"片名","question":"片名"}]}}'
    read -r reply
    [[ "$reply" == *水墨* && "$reply" == *山河* && "$reply" == *88* ]] || exit 12
    echo '{"method":"item/completed","params":{"item":{"id":"a","type":"agentMessage","text":"ok"}}}'
    echo '{"method":"turn/completed","params":{"turn":{"id":"turn","status":"completed"}}}'
    read -r line || exit 0
else
    [[ "$1" = exec && "$2" = --json ]] || exit 6
    text=$(cat)
    [[ "$text" == *"expect $5"* ]] || exit 7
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
    store.chat.draft = "expect " + sandbox
    store.send()
    if mode != .ask {
        store.chat.draft = "followup expect " + sandbox
        store.send(queued:true)
    }
    let deadline = Date().addingTimeInterval(10)
    while store.running && Date() < deadline { pump() }
    precondition(!store.running && store.chat.thread == "mock", mode.rawValue)
    precondition(store.chat.entries.filter { $0.role == "Codex" && $0.text == "ok" }.count == (mode == .ask ? 1 : 2), mode.rawValue)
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
store.ask(["questions": [["id":"q", "question":"取消"]]], id: "old") { _ in fatalError("stale response") }
let old = store.question!
store.clearQuestions("old")
store.answer(old, text: "ignore")
precondition(store.question == nil)
print("Questions OK")
store.flush()
SWIFT
swiftc -module-cache-path "$TMPDIR/ChatGptViewModules" "$work/Workspace.swift" Session.swift Questions.swift CLIExecution.swift "$work/main.swift" -o "$work/check"
"$work/check" "$work/mock" "$work/project"
