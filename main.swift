import SwiftUI
import AppKit

private struct RunningIndicator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSProgressIndicator {
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .small
        indicator.isIndeterminate = true
        indicator.isDisplayedWhenStopped = false
        indicator.setAccessibilityLabel("对话执行中")
        indicator.startAnimation(nil)
        return indicator
    }

    func updateNSView(_ indicator: NSProgressIndicator, context: Context) {}
}

private struct AttachmentIcon: View {
    let path: String
    @State private var preview: NSImage?
    var body: some View {
        Group {
            if let preview = preview {
                Image(nsImage: preview).resizable().scaledToFill()
            } else { Image(systemName: "doc").foregroundColor(.secondary) }
        }.frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 5))
        .onAppear {
            guard Engine.isImage(path) else { return }
            DispatchQueue.global(qos: .utility).async {
                let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                               kCGImageSourceCreateThumbnailWithTransform: true,
                               kCGImageSourceThumbnailMaxPixelSize: 80] as CFDictionary
                guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return }
                DispatchQueue.main.async { preview = NSImage(cgImage: image, size: .zero) }
            }
        }
    }
}

struct Desk: View {
    @Environment(\.colorScheme) private var colorScheme
    private var conversationBackground: Color {
        let channel = colorScheme == .dark ? 33.0 / 255.0 : 1.0
        return Color(.sRGB, red: channel, green: channel, blue: channel)
    }
    @ObservedObject var store: Workspace
    @State private var editorHeight: CGFloat = 66
    @State private var showQueue = false
    @State private var showStop = false
    @State private var dropping = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var localSearch = false
    @State private var hits: [ChatHit] = []
    @State private var searching = false
    @State private var destination: ChatHit?
    @State private var jump = UUID()
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    @State private var settings = false
    @State private var showSidebar = true
    @State private var showArchived = false
    @State private var showModels = false
    @State private var showSpeed = false
    @State private var showComposerPermissions = false
    @State private var showPermissions = false
    @State private var showProjects = false
    @State private var showCreateProject = false
    @State private var newProjectName = ""
    @State private var showLoginChoice = false
    @State private var showLoginProgress = false
    @State private var showAPIKey = false
    @State private var apiKey = ""

    func chooseLogin() {
        guard !store.anyRunning else { store.notice = "请先结束所有项目中的任务，再切换登录方式。"; return }
        guard !store.busy else { return }
        showLoginChoice = true
    }

    private func loginWithChatGPT() {
        showLoginChoice = false
        showLoginProgress = true
        settings = false
        store.login()
    }

    private func loginWithAPIKey() {
        store.cancelLogin()
        apiKey = ""
        showLoginChoice = false
        showLoginProgress = false
        showAPIKey = true
    }

    private func saveAPIKey() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        showAPIKey = false
        settings = false
        store.login(apiKey: key)
        apiKey = ""
    }

    private var loginChoicePanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                    CompatibleSymbol("person.crop.circle.badge.checkmark").font(.system(size: 19)).foregroundColor(.accentColor)
                }.frame(width: 44, height: 44)
                Spacer()
                Button(action: { showLoginChoice = false }) { CompatibleSymbol("xmark") }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary)
            }.padding(.bottom, 18)
            Text("选择登录方式").font(.system(size: 23, weight: .semibold)).tracking(-0.4)
            Text("所有项目共用本机 Codex CLI 的登录凭据").font(.system(size: 13)).foregroundColor(.secondary).padding(.top, 6)
            VStack(spacing: 8) {
                loginMethodRow("使用 ChatGPT", "通过浏览器完成安全登录", "person.crop.circle", loginWithChatGPT)
                loginMethodRow("使用 API Key", "使用 OpenAI API 密钥连接", "key.fill", loginWithAPIKey)
            }.padding(.top, 24)
            Text("切换后，终端中的 Codex 也会使用新的登录方式。")
                .font(.system(size: 11)).foregroundColor(.secondary).padding(.top, 16)
            HStack { Spacer(); Button("取消") { showLoginChoice = false } }.padding(.top, 24)
        }.padding(24).frame(width: 420, height: 360).background(Color(NSColor.controlBackgroundColor))
    }

    private func loginMethodRow(_ title: String, _ detail: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.055))
                    CompatibleSymbol(symbol).font(.system(size: 15)).foregroundColor(.secondary)
                }.frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(.primary)
                    Text(detail).font(.system(size: 11)).foregroundColor(.secondary)
                }
                Spacer()
                CompatibleSymbol("chevron.right").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
            }.padding(11).background(Color(NSColor.textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.06)))
                .cornerRadius(11)
        }.buttonStyle(PlainButtonStyle())
    }

    private var apiKeyPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                    CompatibleSymbol("key.fill").font(.system(size: 18)).foregroundColor(.accentColor)
                }.frame(width: 44, height: 44)
                Spacer()
                Button(action: { showAPIKey = false; apiKey = "" }) { CompatibleSymbol("xmark") }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary)
            }.padding(.bottom, 18)
            Text("配置 OpenAI API Key").font(.system(size: 22, weight: .semibold)).tracking(-0.35)
            Text("密钥由 Codex CLI 保存，首次发送任务时会验证密钥是否可用。")
                .font(.system(size: 13)).foregroundColor(.secondary).padding(.top, 6)
            Text("API Key").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary).padding(.top, 23).padding(.bottom, 8)
            SecureField("粘贴 API Key", text: $apiKey, onCommit: saveAPIKey)
                .textFieldStyle(PlainTextFieldStyle()).padding(.horizontal, 12).padding(.vertical, 11)
                .background(Color(NSColor.textBackgroundColor)).overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.1)))
                .cornerRadius(9)
            HStack {
                CompatibleSymbol("lock.fill").font(.system(size: 10)).foregroundColor(.secondary)
                Text("密钥仅由本机 Codex CLI 管理").font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
            }.padding(.top, 12)
            Spacer(minLength: 24)
            HStack {
                Spacer()
                Button("取消") { showAPIKey = false; apiKey = "" }
                Button("保存") { saveAPIKey() }.disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 440, height: 350).background(Color(NSColor.controlBackgroundColor))
    }

    private var loginProgressPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                    CompatibleSymbol("safari").font(.system(size: 19)).foregroundColor(.accentColor)
                }.frame(width: 44, height: 44)
                Spacer()
                Button(action: { store.cancelLogin(); showLoginProgress = false }) { CompatibleSymbol("xmark") }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary)
            }.padding(.bottom, 18)
            Text("在浏览器中完成登录").font(.system(size: 22, weight: .semibold)).tracking(-0.35)
            Text("浏览器窗口已打开，请完成 ChatGPT 登录。完成后返回此窗口。")
                .font(.system(size: 13)).foregroundColor(.secondary).padding(.top, 6)
            HStack(spacing: 10) {
                if #available(macOS 11.0, *) {
                    ProgressView().scaleEffect(0.65)
                } else {
                    CompatibleSymbol("ellipsis")
                }
                Text(store.status).font(.system(size: 12)).foregroundColor(.secondary)
                Spacer()
            }.padding(12).background(Color(NSColor.textBackgroundColor)).cornerRadius(10).padding(.top, 22)
            if !store.notice.isEmpty {
                Text(store.notice).font(.system(size: 12)).foregroundColor(.red).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
            Spacer(minLength: 24)
            HStack {
                Button("改用 API Key") { loginWithAPIKey() }
                Spacer()
                Button("关闭") { store.cancelLogin(); showLoginProgress = false }
            }
        }.padding(24).frame(width: 440, height: 350).background(Color(NSColor.controlBackgroundColor))
            .onReceive(store.$signedIn) { signedIn in
                if signedIn { showLoginProgress = false }
            }
    }

    func nameProject(create: Bool) {
        if create {
            newProjectName = ""
            showCreateProject = true
            return
        }
        let alert = NSAlert()
        alert.messageText = "重命名项目"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        field.placeholderString = "项目名称"
        field.stringValue = store.project.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.project.name = name
    }

    private func createProject() {
        let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.create(name)
        clearSearch()
        showCreateProject = false
    }

    private var projectsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("我的项目").font(.system(size: 23, weight: .semibold)).tracking(-0.4)
                    Text("管理并切换你的工作空间").font(.system(size: 13)).foregroundColor(.secondary)
                }
                Spacer()
                Button(action: { showProjects = false }) { CompatibleSymbol("xmark") }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary)
            }.padding(.bottom, 22)
            HStack(spacing: 10) {
                CompatibleSymbol("folder").font(.system(size: 15)).foregroundColor(.secondary)
                Text("项目").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
                Spacer()
                Text("\(store.library.projects.count)").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
            }.padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(store.library.projects.enumerated()), id: \.element.id) { index, project in
                        let selected = store.library.projectIndex == index
                        Button {
                            store.select(index, chat: store.waitingChat(in: project))
                            clearSearch()
                            showProjects = false
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10).fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045))
                                    CompatibleSymbol("folder.fill").font(.system(size: 16)).foregroundColor(selected ? .accentColor : .secondary)
                                }.frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(project.name).font(.system(size: 14, weight: .medium)).foregroundColor(.primary).lineLimit(1)
                                    Text("\(project.chats.count) 个对话").font(.system(size: 11)).foregroundColor(.secondary)
                                }
                                Spacer()
                                if let pending = store.waitingChat(in: project) { waitingLabel(store.awaitingApproval(project.chats[pending].id)) } else if store.isRunning(project: project.id) {
                                    RunningIndicator().frame(width: 14, height: 14).compatibleHelp("对话执行中")
                                }
                                if selected { CompatibleSymbol("checkmark.circle.fill").foregroundColor(.accentColor) }
                                else { CompatibleSymbol("chevron.right").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary.opacity(0.65)) }
                            }.padding(10).background(selected ? Color.accentColor.opacity(0.055) : Color(NSColor.textBackgroundColor))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(selected ? 0.09 : 0.055)))
                                .cornerRadius(12).contentShape(RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(PlainButtonStyle())
                    }
                }.padding(.vertical, 2)
            }.frame(maxHeight: .infinity)
            Button {
                showProjects = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { nameProject(create: true) }
            } label: {
                HStack(spacing: 8) {
                    CompatibleSymbol("plus").font(.system(size: 13, weight: .semibold))
                    Text("创建项目").font(.system(size: 13, weight: .medium))
                    Spacer()
                }.foregroundColor(.primary).padding(.horizontal, 14).padding(.vertical, 11)
                    .background(Color.primary.opacity(0.055)).cornerRadius(10)
            }.buttonStyle(PlainButtonStyle()).padding(.top, 16)
        }.padding(24).frame(width: 420, height: 500).background(Color(NSColor.controlBackgroundColor))
    }

    private var createProjectPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                    CompatibleSymbol("folder.badge.plus").font(.system(size: 19)).foregroundColor(.accentColor)
                }.frame(width: 44, height: 44)
                Spacer()
                Button(action: { showCreateProject = false }) { CompatibleSymbol("xmark") }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary)
            }.padding(.bottom, 18)
            Text("创建项目").font(.system(size: 23, weight: .semibold)).tracking(-0.4)
            Text("为新的工作内容创建一个独立空间").font(.system(size: 13)).foregroundColor(.secondary).padding(.top, 6)
            Text("项目名称").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary).padding(.top, 24).padding(.bottom, 8)
            TextField("例如：网站改版", text: $newProjectName, onCommit: createProject)
                .textFieldStyle(PlainTextFieldStyle()).padding(.horizontal, 12).padding(.vertical, 11)
                .background(Color(NSColor.textBackgroundColor)).overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.1)))
                .cornerRadius(9)
            HStack(spacing: 8) {
                CompatibleSymbol("sparkle").foregroundColor(.accentColor)
                Text("创建后会自动切换到新项目").font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
            }.padding(.top, 13)
            Spacer(minLength: 28)
            HStack {
                Spacer()
                Button("取消") { showCreateProject = false }
                Button(action: createProject) {
                    HStack(spacing: 6) { CompatibleSymbol("plus"); Text("创建项目") }
                }.disabled(newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 390, height: 340).background(Color(NSColor.controlBackgroundColor))
    }

    func setAccess(_ access: Access) {
        guard store.project.access != access else { return }
        if access == .full {
            let alert = NSAlert()
            alert.messageText = "为“\(store.project.name)”启用完全访问？"
            alert.informativeText = "Codex 可自动执行命令、修改项目外的文件并联网。此选择将保存在本项目中。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "启用完全访问")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        store.changeAccess(access)
    }

    private func waitingLabel(_ approval: Bool) -> some View {
        Label(approval ? "待审批" : "待回答", systemImage: approval ? "lock.shield.fill" : "questionmark.circle.fill")
            .font(.caption).foregroundColor(.orange).fixedSize()
    }

    func row(_ title: String, _ symbol: String, _ active: Bool, running: Bool = false, waiting: Bool = false, approval: Bool = false, unread: Bool = false, failed: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                CompatibleSymbol(symbol).frame(width: 18)
                Text(title).chatTextStyle().lineLimit(1)
                Spacer()
                if unread {
                    if failed {
                        Image(systemName: "exclamationmark.circle.fill").foregroundColor(.red).help("任务失败")
                    } else {
                        Circle().fill(Color.accentColor).frame(width: 8, height: 8).help("有新回复")
                    }
                }
                if waiting { waitingLabel(approval) } else if running { RunningIndicator().frame(width: 14, height: 14).compatibleHelp("对话执行中") }
            }.padding(.horizontal, 9).padding(.vertical, 7).contentShape(Rectangle())
                .background(active ? Color.primary.opacity(0.09) : Color.clear).cornerRadius(8)
        }.buttonStyle(PlainButtonStyle())
    }

    private func rename(_ chat: Chat) {
        let alert = NSAlert()
        alert.messageText = "重命名对话"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        field.stringValue = chat.title
        field.placeholderString = "留空恢复自动标题"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        store.updateChat(chat.id) { $0.customTitle = value.isEmpty ? nil : value }
    }

    private func clearSearch() {
        query = ""
        localSearch = false
        searchFocused = false
        destination = nil
        hits = []
    }

    private func openHit(_ hit: ChatHit) {
        guard let p = store.library.projects.firstIndex(where: { $0.id == hit.projectID }),
              let c = store.library.projects[p].chats.firstIndex(where: { $0.id == hit.chatID }) else { return }
        store.select(p, chat: c)
        destination = hit
        jump = UUID()
    }

    private var searchKey: String {
        (localSearch ? store.chat.id.uuidString : "*") + term
    }

    private var searchBox: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
            TextField(localSearch ? "搜索当前对话" : "搜索所有项目和对话", text: $query)
                .textFieldStyle(.plain).focused($searchFocused)
                .onSubmit {
                    guard !hits.isEmpty else { return }
                    let index = hits.firstIndex { $0.id == destination?.id } ?? -1
                    openHit(hits[(index + 1) % hits.count])
                    searchFocused = true
                }
                .onExitCommand { clearSearch() }
            if !query.isEmpty || localSearch {
                Button(action: clearSearch) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).help("退出搜索")
            }
        }.padding(.horizontal, 9).padding(.vertical, 7)
            .background(Color.primary.opacity(0.045)).cornerRadius(8)
            .task(id: searchKey) {
                destination = nil
                hits = []
                searching = !term.isEmpty
                guard searching else { return }
                do { try await Task.sleep(nanoseconds: 160_000_000) } catch { return }
                let snapshot = store.library
                let needle = term
                let scope = localSearch ? store.chat.id : nil
                let worker = Task.detached(priority: .userInitiated) { snapshot.matches(needle, only: scope) }
                let results = await withTaskCancellationHandler(operation: { await worker.value },
                                                                onCancel: { worker.cancel() })
                guard !Task.isCancelled else { return }
                hits = results
                searching = false
            }
    }

    private var searchResults: some View {
        LazyVStack(alignment: .leading, spacing: 5) {
            Text(searching ? "搜索中…" : (localSearch ? "当前对话" : "所有项目") + " · \(hits.count) 条结果")
                .font(.caption).foregroundColor(.secondary)
            if !searching && hits.isEmpty { Text("没有匹配的对话消息").foregroundColor(.secondary) }
            ForEach(hits) { hit in
                if let project = store.library.projects.first(where: { $0.id == hit.projectID }),
                   let chat = project.chats.first(where: { $0.id == hit.chatID }) {
                    let heading = (chat.archived == true ? "已归档 · " : "") + project.name + " · " + chat.title
                    Button { openHit(hit) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: heading).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            highlighted(hit.snippet, matching: term).lineLimit(2)
                        }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
                            .background(destination?.id == hit.id ? Color.accentColor.opacity(0.13) : .clear)
                            .cornerRadius(8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.padding(.horizontal, 6)
    }

    private var recentList: some View {
        let chats = store.project.recentChats
        let archived = chats.filter { $0.archived == true }
        return Group {
            chatRows(chats.filter { $0.archived != true })
            if !archived.isEmpty {
                Button { showArchived.toggle() } label: {
                    HStack {
                        Image(systemName: "archivebox")
                        Text("已归档 · \(archived.count)")
                        Spacer()
                        Image(systemName: showArchived ? "chevron.down" : "chevron.right")
                    }.font(.caption).foregroundColor(.secondary).padding(9).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if showArchived { chatRows(archived) }
            }
        }
    }

    private func chatRows(_ chats: [Chat]) -> some View {
        ForEach(chats) { chat in
            let pinned = chat.pinned == true
            row(chat.title, chat.archived == true ? "archivebox" : (pinned ? "pin.fill" : "bubble.left"), store.chat.id == chat.id,
                running: store.isRunning(chat: chat.id), waiting: store.waiting(chat: chat.id), approval: store.awaitingApproval(chat.id),
                unread: chat.unread == true, failed: chat.lastFailed == true) {
                guard let index = store.project.chats.firstIndex(where: { $0.id == chat.id }) else { return }
                clearSearch()
                store.select(store.library.projectIndex, chat: index)
            }.contextMenu {
                if chat.archived != true {
                    Button(pinned ? "取消置顶" : "置顶") { store.updateChat(chat.id) { $0.pinned = !pinned } }
                }
                Button(chat.archived == true ? "恢复到最近" : "归档对话") {
                    store.setArchived(chat.id, chat.archived != true)
                }.disabled(store.isRunning(chat: chat.id))
                Button("重命名…") { rename(chat) }
                Divider()
                Button("删除对话…") {
                    if let index = store.project.chats.firstIndex(where: { $0.id == chat.id }) {
                        store.removeChat(project: store.library.projectIndex, chat: index)
                    }
                }.disabled(store.isRunning(chat: chat.id))
            }
        }
    }

    private func startChat() {
        clearSearch()
        store.newChat()
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                CompatibleSymbol("circle.hexagongrid.fill").font(.system(size: 17))
                Text("ChatGPT").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(action: startChat) { CompatibleSymbol("square.and.pencil") }
                    .buttonStyle(PlainButtonStyle()).compatibleHelp("新对话")
            }.padding(.horizontal, 8).padding(.vertical, 7)
            searchBox
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if !localSearch || term.isEmpty {
                        HStack {
                            Button(action: { showProjects = true }) {
                                HStack(spacing: 4) {
                                    Text("项目").font(.system(size: 11, weight: .medium))
                                    CompatibleSymbol("arrow.up.right").font(.system(size: 8, weight: .semibold))
                                }.foregroundColor(.secondary)
                            }.buttonStyle(PlainButtonStyle()).compatibleHelp("查看我的项目")
                            Spacer()
                            Button(action: { nameProject(create: true) }) { CompatibleSymbol("plus") }
                                .buttonStyle(PlainButtonStyle()).compatibleHelp("创建项目")
                        }.padding(.horizontal, 9).padding(.top, 10).padding(.bottom, 3)
                        ForEach(Array(store.library.projects.enumerated()), id: \.element.id) { index, project in
                            if term.isEmpty || project.name.localizedCaseInsensitiveContains(term) {
                                row(project.name, "folder", store.library.projectIndex == index,
                                    running: store.isRunning(project: project.id), waiting: store.waitingChat(in: project) != nil,
                                    approval: project.chats.contains { store.awaitingApproval($0.id) },
                                    unread: project.chats.contains { $0.unread == true },
                                    failed: project.chats.contains { $0.unread == true && $0.lastFailed == true }) {
                                    store.select(index, chat: store.waitingChat(in: project)); clearSearch()
                                }
                                .contextMenu {
                                    Button("删除项目…") { store.removeProject(project.id) }
                                        .disabled(store.isRunning(project: project.id))
                                }
                            }
                        }
                    }
                    if term.isEmpty {
                        Text("最近").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                            .padding(.horizontal, 9).padding(.top, 17).padding(.bottom, 3)
                        recentList
                    } else { searchResults }
                }
            }
            Divider()
            row(store.status, "person.crop.circle", false) { chooseLogin() }
        }.padding(.horizontal, 10).padding(.vertical, 12).frame(width: 252).background(Color(NSColor.controlBackgroundColor))
    }

    var folders: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("项目文件夹").font(.headline)
                Spacer()
                Button("添加文件夹") { store.choose(folders: true) }
            }
            Text("首个文件夹为命令工作目录。未添加时使用应用内的独立项目目录。").foregroundColor(.secondary)
            ScrollView {
                ForEach(store.project.folders, id: \.self) { path in
                    HStack {
                        Button(URL(fileURLWithPath: path).lastPathComponent) {
                            NSWorkspace.shared.open(URL(fileURLWithPath: path))
                        }
                        Text(path).lineLimit(1).truncationMode(.middle).compatibleHelp(path)
                        Spacer()
                        Button("移除") { store.project.folders.removeAll { $0 == path } }
                    }
                }
            }.frame(height: 90)
        }
    }

    var preferences: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
                    CompatibleSymbol("slider.horizontal.3").font(.system(size: 18)).foregroundColor(.accentColor)
                }.frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("项目设置").font(.system(size: 21, weight: .semibold)).tracking(-0.35)
                    Text(store.project.name).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button("重命名") { nameProject(create: false) }
                Button("完成") { store.save(); settings = false }
            }.padding(.bottom, 18)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        settingsSectionTitle("项目文件夹", symbol: "folder")
                        folders
                    }.settingsCard()

                    VStack(alignment: .leading, spacing: 12) {
                        settingsSectionTitle("模型与指令", symbol: "sparkles")
                        VStack(alignment: .leading, spacing: 6) {
                            Text("模型 ID").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
                            TextField("留空使用 Codex 默认模型", text: $store.project.model)
                                .textFieldStyle(PlainTextFieldStyle()).padding(10)
                                .background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("项目指令").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
                            MultilineEditor(text: $store.project.instructions).frame(height: 86)
                                .padding(7).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
                        }
                    }.settingsCard()

                    VStack(alignment: .leading, spacing: 10) {
                        settingsSectionTitle("权限", symbol: "hand.raised")
                        Button(action: { showPermissions.toggle() }) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(store.project.access.rawValue).font(.system(size: 13, weight: .medium)).foregroundColor(.primary)
                                    Text(store.project.access.explanation).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(2)
                                }
                                Spacer()
                                CompatibleSymbol("chevron.down").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                            }.padding(11).background(Color(NSColor.controlBackgroundColor)).cornerRadius(9)
                        }.buttonStyle(PlainButtonStyle())
                            .popover(isPresented: $showPermissions) { SelectionPanel { accessMenu } }
                        if store.project.access != .full {
                            Toggle("允许命令联网", isOn: $store.project.network).font(.system(size: 12))
                        }
                    }.settingsCard()

                    VStack(alignment: .leading, spacing: 8) {
                        settingsSectionTitle("账户", symbol: "person.crop.circle")
                        HStack {
                            Text(store.status).font(.system(size: 12)).foregroundColor(.secondary)
                            Spacer()
                            Button("切换登录方式") { chooseLogin() }
                        }
                    }.settingsCard()
                }.padding(.bottom, 12)
            }

            HStack {
                Button("删除项目…") { settings = false; store.removeProject(store.project.id) }
                    .foregroundColor(.red).disabled(store.isRunning(project: store.project.id))
                Button("移除当前对话") { settings = false; store.removeChat(project: store.library.projectIndex, chat: store.library.chatIndex) }.foregroundColor(.secondary)
                Spacer()
                Text("更改会自动保存").font(.system(size: 11)).foregroundColor(.secondary)
            }.padding(.top, 12)
        }.padding(22).frame(width: 620, height: 650).background(Color(NSColor.controlBackgroundColor))
    }

    private func settingsSectionTitle(_ title: String, symbol: String) -> some View {
        HStack(spacing: 7) {
            CompatibleSymbol(symbol).font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
            Text(title).font(.system(size: 13, weight: .semibold))
        }
    }

    private func chooseModel(_ name: String) {
        guard !store.busy else { return }
        store.project.model = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let model = store.selectedModelInfo {
            if !store.project.effort.isEmpty && !model.reasoningOptions.contains(where: { $0.id == store.project.effort }) {
                store.project.effort = model.defaultReasoningEffort
            }
            if let tier = store.project.serviceTier,
               !model.serviceTiers.contains(where: { $0.id == tier }) {
                store.project.serviceTier = nil
            }
        }
        showModels = false
        store.save()
    }

    private func chooseEffort(_ effort: String) {
        guard !store.busy else { return }
        store.project.effort = effort
        showSpeed = false
        store.save()
    }

    private func customModel() {
        let alert = NSAlert()
        alert.messageText = "自定义模型 ID"
        alert.informativeText = "此项目的下一轮对话将使用该模型。留空恢复 Codex 默认设置。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 310, height: 26))
        field.stringValue = store.project.model
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn { chooseModel(field.stringValue) }
    }

    private var modelMenu: some View {
        Button(action: { showModels.toggle() }) {
            HStack(spacing: 6) {
                Text(store.selectedModelInfo?.displayName ?? (store.selectedModel.isEmpty ? "选择模型" : store.selectedModel))
                    .font(.system(size: 18, weight: .semibold)).lineLimit(1)
                CompatibleSymbol("chevron.down").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(PlainButtonStyle()).disabled(store.busy)
            .popover(isPresented: $showModels, arrowEdge: .bottom) {
                SelectionPanel {
                    ForEach(store.models) { model in
                        SelectionRow(title: model.displayName, detail: model.description,
                                     selected: store.selectedModel == model.id) {
                            chooseModel(model.id == store.defaultModel ? "" : model.id)
                        }
                    }
                    if !store.defaultModel.isEmpty && !store.models.contains(where: { $0.id == store.defaultModel }) {
                        SelectionRow(title: store.defaultModel, detail: "", selected: store.project.model.isEmpty) {
                            chooseModel("")
                        }
                    }
                    Divider().padding(.vertical, 4)
                    SelectionRow(title: "自定义模型 ID…", detail: "", selected: false) {
                        showModels = false
                        DispatchQueue.main.async { customModel() }
                    }
                    SelectionRow(title: store.loadingModels ? "正在刷新模型列表…" : "刷新模型列表",
                                 detail: "", selected: false) { store.refreshModels() }
                        .disabled(store.loadingModels)
                }
            }
    }

    private var speedMenu: some View {
        let model = store.selectedModelInfo
        let tierID = store.project.serviceTier ?? model?.defaultServiceTier ?? ""
        let tierName = model?.serviceTiers.first(where: { $0.id == tierID })?.name ?? tierID
        let label = [tierName, model?.reasoningOptions.isEmpty == false ? store.selectedEffort : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return Button(action: { showSpeed.toggle() }) {
            HStack(spacing: 5) {
                Text(label.isEmpty ? "速度" : label).lineLimit(1)
                CompatibleSymbol("chevron.down").font(.system(size: 9))
            }.font(.system(size: 12)).foregroundColor(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Capsule())
        }.buttonStyle(PlainButtonStyle()).disabled(store.busy)
            .popover(isPresented: $showSpeed, arrowEdge: .top) {
                SelectionPanel {
                    if let model = model {
                        if !model.serviceTiers.isEmpty {
                            selectionHeading("速度")
                            SelectionRow(title: "使用模型默认值", detail: "", selected: store.project.serviceTier == nil) {
                                store.project.serviceTier = nil
                                store.save()
                                showSpeed = false
                            }
                            ForEach(model.serviceTiers) { tier in
                                SelectionRow(title: tier.name, detail: tier.description,
                                             selected: store.project.serviceTier == tier.id) {
                                    store.project.serviceTier = tier.id
                                    store.save()
                                    showSpeed = false
                                }
                            }
                        }
                        if !model.reasoningOptions.isEmpty {
                            selectionHeading("推理强度")
                            SelectionRow(title: "跟随 CLI", detail: "", selected: store.project.effort.isEmpty) { chooseEffort("") }
                            ForEach(model.reasoningOptions) { option in
                                SelectionRow(title: option.name, detail: option.description,
                                             selected: store.selectedEffort == option.id) { chooseEffort(option.id) }
                            }
                        }
                        if model.serviceTiers.isEmpty && model.reasoningOptions.isEmpty {
                            Text("CLI 未返回此模型的速度或推理选项").foregroundColor(.secondary).padding(12)
                        }
                    } else {
                        Text(store.loadingModels ? "正在读取模型选项…" : "刷新模型列表以读取可用选项")
                            .foregroundColor(.secondary).padding(12)
                    }
                }
            }
    }

    private func selectionHeading(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 3)
    }

    var accessMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            selectionHeading("权限")
            if let active = store.activeAccess {
                Text("当前任务使用「" + active.rawValue + "」。更改从下一轮生效，包含已排队的消息。")
                    .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true).padding(8)
                if store.permissionPending {
                    Button("停止当前任务并取消排队") {
                        showComposerPermissions = false
                        store.stop()
                    }.padding(8)
                }
            }
            ForEach(Access.allCases, id: \.self) { access in
                SelectionRow(title: access.rawValue, detail: access.explanation,
                             selected: store.project.access == access) {
                    setAccess(access)
                    showComposerPermissions = false
                    showPermissions = false
                }
            }
        }.disabled(store.busy && !store.running)
    }

    private var attachmentButton: some View {
        Button(action: { store.choose(folders: false) }) {
            CompatibleSymbol("plus").font(.system(size: 20, weight: .regular))
                .frame(width: 30, height: 30).contentShape(Circle())
        }.buttonStyle(PlainButtonStyle()).compatibleHelp("添加附件（文件或图片）")
            .accessibility(label: Text("添加附件"))
            .disabled(store.busy && !store.running)
    }

    private var permissionButton: some View {
        Button(action: { showComposerPermissions.toggle() }) {
            HStack(spacing: 5) {
                Text((store.permissionPending ? "下轮 · " : "权限 · ") + store.project.access.rawValue).lineLimit(1)
                CompatibleSymbol("chevron.down").font(.system(size: 9))
            }.font(.system(size: 12)).foregroundColor(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 6).contentShape(Capsule())
        }.buttonStyle(PlainButtonStyle()).disabled(store.busy && !store.running)
            .compatibleHelp(store.permissionPending ? "当前任务仍使用" + (store.activeAccess?.rawValue ?? "") + "，下轮切换权限" : store.project.access.explanation)
            .popover(isPresented: $showComposerPermissions, arrowEdge: .top) {
                SelectionPanel { accessMenu }
            }
    }

    @ViewBuilder func history(inset: CGFloat, panelWidth: CGFloat) -> some View {
        if store.chat.entries.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    CompatibleSymbol("folder").font(.system(size: 34)).foregroundColor(.accentColor)
                    Text(store.project.name).font(.largeTitle).lineLimit(2)
                    if store.project.folders.isEmpty {
                        Button("添加项目文件夹") { store.choose(folders: true) }.disabled(store.busy)
                    } else {
                        ForEach(store.project.folders, id: \.self) { path in
                            Text(path).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Text(store.project.access.explanation).foregroundColor(.secondary)
                }.frame(maxWidth: .infinity).padding(.horizontal, inset).padding(.top, 100)
            }.frame(maxWidth: .infinity)
        } else {
            Transcript(destination: destination?.chatID == store.chat.id ? destination : nil, jump: jump, term: term, entries: store.chat.entries, directory: store.workingDirectory.path, running: store.running, store: store, inset: inset, panelWidth: panelWidth)
                .equatable().id(store.chat.id)
        }
    }

    var emptyHome: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            Text("有什么可以帮忙？")
                .font(.system(size: 28, weight: .medium)).tracking(-0.5)
            composer.frame(maxWidth: 720)
            if store.project.folders.isEmpty {
                Button(action: { store.choose(folders: true) }) {
                    HStack(spacing: 5) {
                        CompatibleSymbol("folder.badge.plus")
                        Text("添加项目文件夹")
                    }
                        .font(.system(size: 13)).foregroundColor(.secondary)
                }.buttonStyle(PlainButtonStyle()).disabled(store.busy)
            } else {
                Text(store.project.folders.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer(minLength: 50)
        }.padding(.horizontal, 28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var emptyDraft: Bool {
        store.chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var inputHint: String {
        if store.stopping { return "正在停止，请稍候…" }
        if store.running { return store.canSteer ? "回车补充当前任务，⌘ 回车排队…" : "输入下一条消息，回车排队…" }
        return "输入消息，Shift + 回车换行，可粘贴截图…"
    }

    private func submit() {
        guard store.signedIn else { chooseLogin(); return }
        let queue = store.canSteer && NSApp.currentEvent?.modifierFlags.contains(.command) == true
        store.send(queued: queue)
    }

    private var queueButton: some View {
        Button { showQueue.toggle() } label: {
            Label("排队中 \(store.queuedIDs.count) 条 · 管理", systemImage: "list.number")
        }.buttonStyle(.plain).foregroundColor(.accentColor)
        .popover(isPresented: $showQueue) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("按顺序执行").font(.headline)
                    ForEach(store.queuedIDs, id: \.self) { id in
                        if let entry = store.chat.entries.first(where: { $0.id == id }) {
                            Divider()
                            Text(verbatim: entry.text).lineLimit(3)
                            HStack {
                                Button("上移") { store.moveEarlier(id) }.disabled(store.queuedIDs.first == id)
                                Button("撤回编辑") { store.recover(id); showQueue = false }
                                Spacer()
                                Button("取消排队") { store.cancelQueued(id) }
                            }
                        }
                    }
                }.padding(14)
            }.frame(width: 330, height: 240)
        }
    }

    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                ForEach(store.chat.attachments, id: \.self) { path in
                    HStack(spacing: 6) {
                        AttachmentIcon(path: path)
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 135)
                        Button { store.chat.attachments.removeAll { $0 == path } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }.buttonStyle(.plain).accessibilityLabel("移除附件")
                    }.padding(6).background(Color.primary.opacity(0.055)).cornerRadius(9).help(path)
                }
            }
        }.frame(height: 55)
    }

    private var stopButton: some View {
        Button {
            if store.queuedIDs.isEmpty { store.stop() } else { showStop = true }
        } label: {
            Image(systemName: "stop.circle").font(.system(size: 19))
                .frame(width: 28, height: 28).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel("停止当前对话的任务")
        .help("停止当前对话的任务").disabled(store.stopping)
        .popover(isPresented: $showStop) {
            VStack(alignment: .leading, spacing: 10) {
                Text("当前对话还有 \(store.queuedIDs.count) 条排队消息").font(.headline)
                Button("停止当前任务，继续队列") { showStop = false; store.stop(continueQueue: true) }
                Button("停止当前任务并取消排队") { showStop = false; store.stop() }
                Button("返回") { showStop = false }
            }.padding()
        }
    }

    private func taskStatus(_ start: Date) -> some View {
        let label = store.progress
        return HStack(spacing: 7) {
            if store.question != nil {
                Image(systemName: "questionmark.circle.fill").foregroundColor(.orange)
            } else {
                RunningIndicator().frame(width: 13, height: 13)
            }
            Text(verbatim: label).lineLimit(1).truncationMode(.tail).help(label)
            Spacer(minLength: 6)
            TimelineView(.periodic(from: start, by: 1)) { context in
                Text(durationText(max(0, Int(context.date.timeIntervalSince(start)))))
                    .monospacedDigit().fixedSize()
            }
        }.font(.caption).foregroundColor(.secondary)
    }

    var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let start = store.startedAt { taskStatus(start) }
            if let question = store.question {
                QuestionCard(item: question, store: store).id(question.id)
            }
            if store.project.access == .readOnly {
                HStack {
                    Text("只读模式无法创建或修改文件。").foregroundColor(.secondary)
                    Spacer()
                    Button(store.running ? "下轮改为按需审批" : "切换到按需审批") { setAccess(.ask) }
                        .compatibleHelp("允许在项目内写入，申请额外权限时询问")
                }.font(.callout)
            }
            if !store.notice.isEmpty {
                HStack {
                    Text(store.notice).foregroundColor(.red).lineLimit(4)
                    Spacer()
                    Button("关闭") { store.notice = "" }
                }
            }
            if !store.queuedIDs.isEmpty { queueButton.disabled(store.stopping) }
            if !store.chat.attachments.isEmpty { attachments }
            Composer(text: $store.chat.draft, hint: inputHint, focusRequest: store.focusRequest, receiveFiles: store.attach,
                     receiveImage: store.pasteImage, resize: { editorHeight = $0 }) {
                submit()
            }.frame(height: store.question == nil ? editorHeight : min(90, editorHeight)).id(store.chat.id)
            HStack {
                attachmentButton
                permissionButton
                speedMenu
                Spacer(minLength: 0)
                if store.busy {
                    if !store.running { RunningIndicator().frame(width: 16, height: 16) }
                    stopButton
                }
                if store.canSteer && !store.stopping {
                    EnqueueButton(disabled: emptyDraft) { store.send(queued: true) }
                }
                if store.signedIn && !store.stopping && (!store.busy || store.running) {
                    Button(action: { store.send() }) {
                        HStack(spacing: 3) {
                            if store.running && !store.canSteer { Text("排队").font(.caption) }
                            CompatibleSymbol("arrow.up.circle.fill").font(.system(size: 29))
                        }
                            .foregroundColor(emptyDraft ? .secondary : .primary)
                    }.buttonStyle(PlainButtonStyle()).disabled(emptyDraft)
                        .compatibleHelp(store.running ? (!store.canSteer ? "排队（回车）" : "补充到当前任务（回车）") : "发送（回车）")
                } else if !store.busy {
                    Button("选择登录方式") { chooseLogin() }
                }
            }.padding(.horizontal, 2)
        }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
            .background(Color(NSColor.textBackgroundColor)).cornerRadius(24)
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.12 : 0.035), radius: 12, y: 3)
            .frame(maxWidth: .infinity).padding(.vertical, 18)
    }

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar { sidebar; Divider() }
            GeometryReader { panel in
                let inset = (max(25, panel.size.width * 0.07 - 16) / 3).rounded()
                VStack(spacing: 0) {
                    HStack(spacing: 9) {
                        Button(action: { withAnimation(.easeInOut(duration: 0.18)) { showSidebar.toggle() } }) {
                            CompatibleSymbol("sidebar.left")
                        }.compatibleHelp(showSidebar ? "收起侧边栏" : "展开侧边栏")
                        modelMenu
                        Spacer()
                        Button(action: { store.choose(folders: true) }) {
                            HStack(spacing: 5) {
                                CompatibleSymbol("folder.badge.plus")
                                Text(store.project.folders.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "添加文件夹")
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }.buttonStyle(PlainButtonStyle()).disabled(store.busy)
                            .compatibleHelp("添加项目文件夹。当前工作目录为 " + store.workingDirectory.path)
                        Button(action: { settings = true }) { CompatibleSymbol("slider.horizontal.3") }
                            .compatibleHelp("项目设置").disabled(store.busy)
                    }.padding(14)
                    Divider()
                    if store.chat.archived == true {
                        HStack {
                            Label("已归档，发送新消息将恢复此对话", systemImage: "archivebox")
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("恢复到最近") { store.setArchived(store.chat.id, false) }
                        }.font(.caption).padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    if store.chat.entries.isEmpty {
                        emptyHome
                    } else {
                        history(inset: inset, panelWidth: panel.size.width)
                        Group {
                            if let request = store.approval {
                                ApprovalCard(item: request, store: store, stop: stopButton).id(request.id)
                                    .padding(.vertical, 12)
                            } else { composer }
                        }.frame(maxWidth: 820).padding(.horizontal, inset).frame(maxWidth: .infinity)
                    }
                }
            }.background(conversationBackground)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(dropping ? Color.accentColor : .clear, lineWidth: 3).allowsHitTesting(false))
            .onDrop(of: ["public.file-url"], isTargeted: $dropping) { providers in
                let chatID = store.chat.id
                for provider in providers {
                    provider.loadDataRepresentation(forTypeIdentifier: "public.file-url") { data, _ in
                        DispatchQueue.main.async {
                            guard store.chat.id == chatID, let data = data,
                                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                                store.notice = "未添加文件，请在目标对话中重新拖放。"
                                return
                            }
                            store.attach([url])
                        }
                    }
                }
                return true
            }
            .onChange(of: store.chat.id) { _ in
                showQueue = false
                showStop = false
                if store.chat.archived == true { showArchived = true }
            }
            .onChange(of: store.queuedIDs) { ids in
                showStop = false
                if ids.isEmpty { showQueue = false }
            }
        }.onChange(of: store.attentionCount) { count in
            NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
        }.onAppear {
            let count = store.attentionCount
            NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
        }.onReceive(NotificationCenter.default.publisher(for: .deskShortcut)) { note in
            switch note.object as? String {
            case "n": startChat()
            case "b": showSidebar.toggle()
            case "k", "f":
                localSearch = (note.object as? String) == "f"
                showSidebar = true
                DispatchQueue.main.async { searchFocused = true }
            case ",": if !store.busy { settings = true }
            case "o": if !store.busy || store.running { store.choose(folders: false) }
            default: break
            }
        }.sheet(isPresented: $settings) { preferences }
            .sheet(isPresented: $showProjects) { projectsPanel }
            .sheet(isPresented: $showCreateProject) { createProjectPanel }
            .sheet(isPresented: $showLoginChoice) { loginChoicePanel }
            .sheet(isPresented: $showAPIKey) { apiKeyPanel }
            .sheet(isPresented: $showLoginProgress) { loginProgressPanel }
    }
}

private extension View {
    func settingsCard() -> some View {
        self.padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(NSColor.textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.055)))
            .cornerRadius(13)
    }
}

private struct EnqueueButton: View {
    let disabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "clock").font(.system(size: 11))
                Text("排队").font(.system(size: 12))
            }
            .fixedSize()
            .foregroundColor(hovering && !disabled ? .primary : .secondary)
            .padding(.horizontal, 7).frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(hovering && !disabled ? 0.065 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(disabled)
        .onHover { hovering = $0 }
        .accessibilityLabel("排队发送")
        .help("当前任务结束后按顺序执行（⌘ 回车）")
    }
}

private struct ApprovalCard<Stop: View>: View {
    let item: CLIApproval
    let store: Workspace
    let stop: Stop
    @State private var ready = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "lock.shield.fill").foregroundColor(.orange)
                Text(item.title).font(.headline)
                Text(verbatim: item.project).foregroundColor(.secondary).lineLimit(1)
                Spacer()
                stop
            }
            ScrollView {
                Text(verbatim: item.details).font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }.frame(height: 144).background(Color.primary.opacity(0.045)).cornerRadius(8)
            HStack {
                Text("仅对当前任务生效").font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("拒绝") { store.decide(item, allow: false) }
                Button(item.allowTitle) { store.decide(item, allow: true) }
            }.disabled(!ready)
        }.padding(14).background(Color(NSColor.textBackgroundColor)).cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.45)))
            .task {
                // Prevent a double click from also answering the next request.
                do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
                ready = true
            }
    }
}

private struct QuestionCard: View {
    let item: CLIQuestion
    let store: Workspace
    @State private var response = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Codex 需要你的选择").font(.headline)
                Spacer()
                Button("跳过") { store.answer(item, text: nil) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: item.title).fixedSize(horizontal: false, vertical: true)
                    ForEach(item.options.indices, id: \.self) { index in
                        Button(action: { store.answer(item, text: item.options[index].label) }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: item.options[index].label).foregroundColor(.accentColor)
                                Text(verbatim: item.options[index].detail).font(.caption).foregroundColor(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(PlainButtonStyle())
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: item.options.isEmpty ? 55 : 114)
            if item.acceptsText {
                HStack {
                    if item.secret { SecureField("回答将发送给 Codex", text: $response) }
                    else { TextField("输入回答", text: $response) }
                    Button("提交") { store.answer(item, text: response) }
                        .disabled(response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.padding(10).background(Color.primary.opacity(0.05)).cornerRadius(10)
    }
}

private struct SelectionPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) { content }.padding(6)
        }.frame(width: 320).frame(maxHeight: 460)
    }
}

private struct SelectionRow: View {
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 11)).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if selected { Text("✓").font(.system(size: 14, weight: .medium)) }
            }.padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                .background(hovering ? Color.primary.opacity(0.07) : Color.clear)
                .cornerRadius(8).contentShape(Rectangle())
        }.buttonStyle(PlainButtonStyle()).onHover { hovering = $0 }
    }
}

private func durationText(_ seconds: Int) -> String {
    if seconds < 1 { return "不足 1 秒" }
    if seconds < 60 { return "\(seconds) 秒" }
    if seconds < 3600 { return "\(seconds / 60) 分 \(seconds % 60) 秒" }
    return "\(seconds / 3600) 小时 \(seconds / 60 % 60) 分"
}

struct Message: View, Equatable {
    let fallbackDirectory: URL
    static func == (lhs: Message, rhs: Message) -> Bool { lhs.width == rhs.width && lhs.entry == rhs.entry && lhs.fallbackDirectory == rhs.fallbackDirectory }
    let entry: Entry
    let width: CGFloat
    let recover: (Bool) -> Void
    let cancel: () -> Void

    @State private var copyFeedback: String?
    @State private var resetCopy: DispatchWorkItem?

    var copyButton: some View {
        Button {
            let board = NSPasteboard.general
            board.clearContents()
            copyFeedback = board.setString(entry.text, forType: .string) ? "已复制" : "复制失败"
            resetCopy?.cancel()
            let job = DispatchWorkItem { copyFeedback = nil }
            resetCopy = job
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: job)
        } label: {
            if let feedback = copyFeedback { Text(feedback).font(.caption) }
            else { CompatibleSymbol("doc.on.doc") }
        }.buttonStyle(.plain).foregroundColor(.secondary).help("复制整条消息")
            .accessibilityLabel(copyFeedback ?? "复制整条消息")
            .onDisappear { resetCopy?.cancel(); resetCopy = nil; copyFeedback = nil }
    }

    @ViewBuilder var content: some View {
        if #available(macOS 12, *) {
            Text(verbatim: entry.text).textSelection(.enabled)
        } else { Text(verbatim: entry.text) }
    }

    var body: some View {
        VStack(alignment: entry.role == "你" ? .trailing : .leading, spacing: 6) {
            if entry.role == "你" {
                content.lineSpacing(ChatTypography.spacing).padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Color.primary.opacity(0.075)).cornerRadius(18)
                    .frame(maxWidth: width * 0.76, alignment: .trailing)
                HStack {
                    if let outcome = entry.outcome, let seconds = entry.elapsed, entry.delivery == nil {
                        Text(outcome + " · " + durationText(seconds)).foregroundColor(.secondary)
                    }
                    if entry.delivery == nil || entry.delivery == "已追加" {
                        Button { recover(false) } label: { Image(systemName: "pencil") }
                            .buttonStyle(.plain).foregroundColor(.secondary)
                            .help("放回输入框编辑，发送为新消息，保留原对话")
                            .accessibilityLabel("编辑为新消息")
                    }
                    if let state = entry.delivery {
                        Text(state).foregroundColor(.secondary)
                        if state == "排队中" { Button("取消", action: cancel) }
                        if ["未发送", "已取消", "发送状态未知"].contains(state) {
                            Button("恢复到输入框") { recover(false) }
                            if state == "未发送" { Button("重新发送") { recover(true) } }
                        }
                    }
                    copyButton
                }.font(.caption)
            } else if entry.role == "Codex" {
                LongReply(directory: entry.workingDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) },
                          fallback: fallbackDirectory, text: entry.text, width: width).frame(width: width).fixedSize(horizontal: false, vertical: true)
                copyButton
            } else {
                HStack {
                    Text(entry.role).font(.headline).foregroundColor(entry.role == "错误" ? .red : .secondary)
                    Spacer()
                    copyButton
                }
                content.font(.system(.callout, design: .monospaced))
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045)).cornerRadius(9)
            }
        }.chatTextStyle().frame(maxWidth: .infinity, alignment: entry.role == "你" ? .trailing : .leading)

    }
}

extension Notification.Name {
    static let deskShortcut = Notification.Name("ChatGptView.deskShortcut")
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var confirmedExit = false

    var presentExitAlert: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }

    private func confirmExit() -> Bool {
        guard store.anyRunning else { return true }
        let alert = NSAlert()
        alert.messageText = "还有任务正在运行"
        alert.informativeText = "后台运行会隐藏窗口，点击 Dock 图标可返回。退出将停止所有项目的任务，排队消息将保留为未发送。"
        alert.addButton(withTitle: "后台运行")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "停止全部并退出")
        switch presentExitAlert(alert) {
        case .alertFirstButtonReturn: window.orderOut(nil); return false
        case .alertThirdButtonReturn: confirmedExit = true; return true
        default: return false
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { store.markRead() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmExit() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        confirmedExit || confirmExit() ? .terminateNow : .terminateCancel
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }
    private let updates = UpdateChecker()
    let store: Workspace

    init(store: Workspace) {
        self.store = store
        super.init()
    }

    override convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let current = support.appendingPathComponent("ChatGptView")
        self.init(store: Workspace(root: current))
    }
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        store.isVisible = { [weak self] in self?.window?.isKeyWindow == true }
        window.delegate = self
        window.title = ""
        window.contentView = NSHostingView(rootView: Desk(store: store))
        window.minSize = NSSize(width: 740, height: 530)
        window.center()
        window.setFrameAutosaveName("ChatGptViewNative")
        window.isReleasedWhenClosed = false
        let menu = NSMenu()
        NSApp.mainMenu = menu
        let appMenu = NSMenu()
        menu.addItem(withTitle: "ChatGptView", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "检查更新…", action: #selector(UpdateChecker.checkNow), keyEquivalent: "").target = updates
        appMenu.addItem(withTitle: "当前版本 \(updates.currentVersion ?? "未知")", action: nil, keyEquivalent: "").isEnabled = false
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 ChatGptView", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let chats = NSMenu(title: "对话")
        menu.addItem(withTitle: "对话", action: nil, keyEquivalent: "").submenu = chats
        for (title, key) in [("新建对话","n"), ("搜索所有对话","k"), ("搜索当前对话","f"),
                             ("切换侧边栏","b"), ("添加附件…","o"), ("项目设置…",",")] {
            chats.addItem(withTitle: title, action: #selector(shortcut(_:)), keyEquivalent: key).target = self
        }
        let edit = NSMenu(title: "编辑")
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        for (title, selector, key) in [("撤销","undo:","z"), ("剪切","cut:","x"), ("复制","copy:","c"),
                                       ("粘贴","paste:","v"), ("全选","selectAll:","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.checkLogin()
        updates.check()
    }
    @objc private func shortcut(_ sender: NSMenuItem) {
        guard window.attachedSheet == nil, NSApp.modalWindow == nil else { return }
        window.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .deskShortcut, object: sender.keyEquivalent)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { store.stopAll(); store.flush() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
