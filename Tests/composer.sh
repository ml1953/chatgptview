#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/mock" <<'MOCK'
#!/bin/bash
read -r line
echo '{"id":1,"result":{}}'
read -r line
read -r line
echo '{"id":2,"result":{"thread":{"id":"demo"}}}'
read -r line
echo '{"id":11,"result":{"turn":{"id":"turn"}}}'
echo '{"id":101,"method":"item/commandExecution/requestApproval","params":{"command":"mock-check","cwd":"/tmp"}}'
read -r line
echo '{"method":"turn/completed","params":{"turn":{"id":"turn","status":"completed"}}}'
read -r line
MOCK
chmod +x "$work/mock"
sed 's|process.executableURL = URL(fileURLWithPath: "/usr/bin/env")|process.executableURL = URL(fileURLWithPath: CommandLine.arguments[2])|' Workspace.swift > "$work/Workspace.swift"
sed '/^signal(SIGPIPE/,$d' main.swift > "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
signal(SIGPIPE, SIG_IGN)
setbuf(stdout, nil)
let app = NSApplication.shared
let store = Workspace(root: URL(fileURLWithPath: CommandLine.arguments[1]))
store.signedIn = true
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
                      styleMask: [.titled], backing: .buffered, defer: false)
let host = NSHostingView(rootView: Desk(store: store))
window.contentView = host
func pump() {
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    host.layoutSubtreeIfNeeded()
}
func findEditor(_ view: NSView) -> ComposerTextView? {
    if let editor = view as? ComposerTextView { return editor }
    for subview in view.subviews {
        if let editor = findEditor(subview) { return editor }
    }
    return nil
}
pump()
guard let editor = findEditor(host) else { fatalError("Editor missing") }
let inputScroll = editor.enclosingScrollView!
precondition(!inputScroll.hasVerticalScroller)
let initial = inputScroll.frame.height
store.chat.draft = String(repeating: "多行输入\n", count: 25)
pump()
let expanded = editor.enclosingScrollView!.frame.height
print("Editor heights", initial, expanded)
precondition(expanded > initial && expanded <= 200)
editor.scrollRangeToVisible(NSRange(location: (editor.string as NSString).length, length: 0))
pump()
precondition(!inputScroll.hasVerticalScroller && inputScroll.documentVisibleRect.minY > 0)
editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
pump()
precondition(inputScroll.documentVisibleRect.minY < 5)
print("Composer scrolls both ways without a scrollbar track")
store.chat.draft = ""
pump()
precondition(editor.enclosingScrollView!.frame.height == initial)
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let png = try Data(contentsOf: URL(fileURLWithPath: "Install.png"))
board.setData(png, forType: .png)
precondition(editor.pasteAttachment(from: board))
pump()
precondition(store.chat.attachments.count == 1)
let saved = try Data(contentsOf: URL(fileURLWithPath: store.chat.attachments[0]))
precondition(saved == png)
board.clearContents()
board.writeObjects([URL(fileURLWithPath: "LICENSE").absoluteURL as NSURL])
precondition(editor.pasteAttachment(from: board))
precondition(store.chat.attachments.count == 2)
store.chat.entries.append(Entry(role: "你", text: "恢复测试", delivery: "未发送"))
pump()
precondition(findEditor(host) != nil)
print("Window, editor resize, screenshot and file paste OK")
let reply = LongReply.ReplyView(frame: NSRect(x: 0, y: 0, width: 520, height: 500))
let payload = "    let url = \"[doc](./a.md)\"\n\n    print(url)\n"
let example = "解答\n\n~~~swift\n" + payload + "~~~\n\n第二段\n\n~~~sh\necho hello\n~~~"
let rich = MarkdownReply.render(example, directory: URL(fileURLWithPath: "/tmp"))!
reply.textStorage!.setAttributedString(rich)
reply.rebuildControls()
reply.layoutManager!.ensureLayout(for: reply.textContainer!)
reply.positionControls(width: 520)
let buttons = reply.subviews.compactMap { $0 as? LongReply.CodeButton }.sorted { $0.frame.minY < $1.frame.minY }
precondition(buttons.count == 2 && buttons[0].frame.maxY < buttons[1].frame.minY)
buttons[0].copyBlock(to: board)
precondition(board.string(forType: .string) == payload && buttons[0].title == "已复制")
buttons[1].copyBlock(to: board)
precondition(board.string(forType: .string) == "echo hello\n")
precondition(buttons[0].normalTitle.contains("swift"))
print("Two independent code buttons, indentation, blank lines and literal links OK")
let controller = AppDelegate(store: store)
controller.window = window
controller.presentExitAlert = { _ in fatalError("Unexpected idle alert") }
precondition(controller.windowShouldClose(window))
store.chat.draft = "Task"
store.send()
precondition(store.running)
store.chat.draft = "保留输入"
for _ in 0..<10 where store.approval == nil { pump() }
pump()
precondition(store.approval?.details.contains("mock-check") == true)
precondition(findEditor(host) == nil)
let pending = store.chat.id
store.newChat()
pump()
precondition(findEditor(host) != nil && store.approval == nil)
store.select(0, chat: store.project.chats.firstIndex { $0.id == pending }!)
pump()
precondition(store.chat.draft == "保留输入" && store.approval != nil && findEditor(host) == nil)
print("Inline approval appears only in the requesting conversation and preserves the draft")
controller.presentExitAlert = { _ in .alertSecondButtonReturn }
precondition(!controller.windowShouldClose(window) && store.running)
controller.presentExitAlert = { _ in .alertFirstButtonReturn }
precondition(controller.applicationShouldTerminate(app) == .terminateCancel && store.running)
precondition(!window.isVisible)
controller.presentExitAlert = { _ in .alertThirdButtonReturn }
precondition(controller.windowShouldClose(window))
controller.presentExitAlert = { _ in fatalError("Repeated confirmation") }
precondition(controller.applicationShouldTerminate(app) == .terminateNow)
store.stopAll()
store.flush()
print("Idle close, cancel, background and confirmed termination OK")
var unread = ReplyCounter()
var partial = Entry(role: "Codex", text: "部分")
unread.record(partial)
partial.text += "内容"
unread.record(partial)
unread.record(Entry(role: "进度", text: "等待"))
precondition(unread.count == 1)
unread.record(Entry(role: "Codex", text: "下条消息"))
precondition(unread.count == 2)
print("Streaming replies are counted once")
let entries = (0..<80).map { Entry(role: "你", text: "测试消息 \($0)") }
func transcript(_ index: Int) -> Transcript {
    let hit = ChatHit(projectID: store.project.id, chatID: store.chat.id, entryID: entries[index].id, snippet: entries[index].text)
    return Transcript(destination: hit, jump: UUID(), term: "测试", entries: entries, directory: "/", running: false, store: store, inset: 20, panelWidth: 720)
}
let reader = NSHostingView(rootView: transcript(38))
window.contentView = reader
window.alphaValue = 0
window.orderFront(nil)
func findScroll(_ view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for child in view.subviews {
        if let scroll = findScroll(child) { return scroll }
    }
    return nil
}
reader.layoutSubtreeIfNeeded()
RunLoop.current.run(until: Date().addingTimeInterval(0.8))
guard let scroll = findScroll(reader) else { fatalError("Transcript missing") }
let middle = scroll.documentVisibleRect.minY
reader.rootView = transcript(12)
reader.layoutSubtreeIfNeeded()
RunLoop.current.run(until: Date().addingTimeInterval(0.8))
let early = findScroll(reader)!.documentVisibleRect.minY
print("Long chat search offsets", middle, early)
precondition(middle > early + 500 && early > 300 && early < 1550)
SWIFT
swiftc -target x86_64-apple-macosx12.0 -module-cache-path "$TMPDIR/ChatGptViewModules" "$work/main.swift" "$work/Workspace.swift" Session.swift Questions.swift CLIExecution.swift Composer.swift Activity.swift Transcript.swift FileActions.swift Updates.swift -o "$work/check"
"$work/check" "$work/data" "$work/mock"
