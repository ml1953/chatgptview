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

struct Desk: View {
    @Environment(\.colorScheme) private var colorScheme
    private var conversationBackground: Color {
        let channel = colorScheme == .dark ? 33.0 / 255.0 : 1.0
        return Color(.sRGB, red: channel, green: channel, blue: channel)
    }
    @ObservedObject var store: Workspace
    @State private var query = ""
    @State private var settings = false
    @State private var showSidebar = true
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
        guard !store.busy && !store.anyRunning else { return }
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
        query = ""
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
                            store.select(index)
                            query = ""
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
                                if store.isRunning(project: project.id) {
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

    func row(_ title: String, _ symbol: String, _ active: Bool, running: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                CompatibleSymbol(symbol).frame(width: 18)
                Text(title).chatTextStyle().lineLimit(1)
                Spacer()
                if running { RunningIndicator().frame(width: 14, height: 14).compatibleHelp("对话执行中") }
            }.padding(.horizontal, 9).padding(.vertical, 7).contentShape(Rectangle())
                .background(active ? Color.primary.opacity(0.09) : Color.clear).cornerRadius(8)
        }.buttonStyle(PlainButtonStyle())
    }

    private var chatResults: [(projectIndex: Int, chatIndex: Int, chat: Chat)] {
        store.library.projects.enumerated().flatMap { projectIndex, project in
            project.chats.enumerated().compactMap { chatIndex, chat in
                let inCurrentProject = projectIndex == store.library.projectIndex
                let matches = query.isEmpty || chat.title.localizedCaseInsensitiveContains(query) ||
                    chat.entries.contains(where: { $0.text.localizedCaseInsensitiveContains(query) })
                guard (query.isEmpty ? inCurrentProject : matches) else { return nil }
                return (projectIndex, chatIndex, chat)
            }
        }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                CompatibleSymbol("circle.hexagongrid.fill").font(.system(size: 17))
                Text("ChatGPT").font(.system(size: 14, weight: .semibold))
                CompatibleSymbol("chevron.down").font(.system(size: 9, weight: .semibold)).foregroundColor(.secondary)
                Spacer()
                Button(action: { query = ""; store.newChat() }) { CompatibleSymbol("square.and.pencil") }
                    .buttonStyle(PlainButtonStyle()).compatibleHelp("新对话")
            }.padding(.horizontal, 8).padding(.vertical, 7)
            TextField("搜索对话", text: $query).textFieldStyle(PlainTextFieldStyle())
                .padding(.horizontal, 9).padding(.vertical, 7)
                .background(Color.primary.opacity(0.045)).cornerRadius(8)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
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
                        if query.isEmpty || project.name.localizedCaseInsensitiveContains(query) {
                            row(project.name, "folder", store.library.projectIndex == index,
                                running: store.isRunning(project: project.id)) {
                                store.select(index); query = ""
                            }
                            .contextMenu {
                                Button("删除项目…") { store.removeProject(project.id) }
                                    .disabled(store.isRunning(project: project.id))
                            }
                        }
                    }
                    Text("最近").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                        .padding(.horizontal, 9).padding(.top, 17).padding(.bottom, 3)
                    ForEach(Array(chatResults.enumerated()), id: \.element.chat.id) { _, result in
                        row(result.chat.title, "bubble.left",
                            store.library.projectIndex == result.projectIndex && store.library.chatIndex == result.chatIndex,
                            running: store.isRunning(chat: result.chat.id)) {
                            store.select(result.projectIndex, chat: result.chatIndex)
                            query = ""
                        }
                        .contextMenu {
                            Button(action: {
                                store.removeChat(project: result.projectIndex, chat: result.chatIndex)
                            }) {
                                HStack {
                                    CompatibleSymbol("trash")
                                    Text("删除对话")
                                }
                            }.disabled(store.isRunning(chat: result.chat.id))
                        }
                    }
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
            Transcript(entries: store.chat.entries, directory: store.workingDirectory.path, running: store.running, store: store, inset: inset, panelWidth: panelWidth)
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

    var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            ForEach(store.chat.attachments, id: \.self) { path in
                Button("×  " + URL(fileURLWithPath: path).lastPathComponent) {
                    store.chat.attachments.removeAll { $0 == path }
                }.compatibleHelp(path)
            }
            Composer(text: $store.chat.draft,
                     hint: store.running ? (!store.canSteer ? "输入下一条消息，回车排队…" : "继续补充到当前任务，或排队等下一轮…") : "输入消息，Shift + 回车换行…") {
                store.send()
            }.frame(height: 66).id(store.chat.id)
            HStack {
                attachmentButton
                permissionButton
                speedMenu
                Spacer(minLength: 0)
                if store.busy {
                    if #available(macOS 11.0, *) {
                        ProgressView().scaleEffect(0.55).frame(width: 20, height: 20)
                    } else {
                        Text("…").frame(width: 20, height: 20)
                    }
                    Button(action: { store.stop() }) { CompatibleSymbol("stop.fill") }
                        .compatibleHelp("停止当前任务和待执行指令")
                }
                if store.canSteer {
                    Button("排队") { store.send(queued: true) }
                        .disabled(emptyDraft).compatibleHelp("当前任务结束后按顺序执行")
                }
                if store.signedIn && (!store.busy || store.running) {
                    Button(action: { store.send() }) {
                        CompatibleSymbol("arrow.up.circle.fill").font(.system(size: 29))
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
                    if store.chat.entries.isEmpty {
                        emptyHome
                    } else {
                        history(inset: inset, panelWidth: panel.size.width)
                        composer.frame(maxWidth: 820).padding(.horizontal, inset).frame(maxWidth: .infinity)
                    }
                }
            }.background(conversationBackground)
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

struct Message: View, Equatable {
    let fallbackDirectory: URL
    static func == (lhs: Message, rhs: Message) -> Bool { lhs.width == rhs.width && lhs.entry == rhs.entry && lhs.fallbackDirectory == rhs.fallbackDirectory }
    let entry: Entry
    let width: CGFloat
    let cancel: () -> Void

    var copyButton: some View {
        Button(action: {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.text, forType: .string)
        }) { CompatibleSymbol("doc.on.doc") }
            .buttonStyle(PlainButtonStyle()).foregroundColor(.secondary).compatibleHelp("复制")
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
                    if let state = entry.delivery {
                        Text(state).foregroundColor(.secondary)
                        if state == "排队中" { Button("取消", action: cancel) }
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let updates = UpdateChecker()
    let store: Workspace = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let current = support.appendingPathComponent("ChatGptView")
        return Workspace(root: current)
    }()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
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
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { store.stopAll(); store.flush() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
