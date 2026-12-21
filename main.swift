import SwiftUI
import AppKit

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

    func chooseLogin() {
        guard !store.busy else { return }
        let alert = NSAlert()
        alert.messageText = "选择登录方式"
        alert.informativeText = "所有项目共用本机 Codex CLI 的登录凭据。切换后，终端中的 Codex 也会使用新的登录方式。"
        alert.addButton(withTitle: "使用 API Key")
        alert.addButton(withTitle: "使用 ChatGPT")
        alert.addButton(withTitle: "取消")
        let choice = alert.runModal()
        if choice == .alertSecondButtonReturn {
            settings = false
            store.login()
            return
        }
        guard choice == .alertFirstButtonReturn else { return }
        let prompt = NSAlert()
        prompt.messageText = "配置 OpenAI API Key"
        prompt.informativeText = "密钥由 Codex CLI 保存。首次发送任务时会验证密钥是否可用。"
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 26))
        field.placeholderString = "粘贴 API Key"
        prompt.accessoryView = field
        prompt.window.initialFirstResponder = field
        prompt.addButton(withTitle: "保存")
        prompt.addButton(withTitle: "取消")
        defer { field.stringValue = "" }
        guard prompt.runModal() == .alertFirstButtonReturn else { return }
        settings = false
        store.login(apiKey: field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func nameProject(create: Bool) {
        let alert = NSAlert()
        alert.messageText = create ? "创建项目" : "重命名项目"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        field.placeholderString = "项目名称"
        field.stringValue = create ? "" : store.project.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if create { store.create(name); query = "" }
        else { store.project.name = name }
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

    func row(_ title: String, _ symbol: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                CompatibleSymbol(symbol).frame(width: 18)
                Text(title).chatTextStyle().lineLimit(1)
                Spacer()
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
                        Text("项目").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                        Spacer()
                        Button(action: { nameProject(create: true) }) { CompatibleSymbol("plus") }
                            .buttonStyle(PlainButtonStyle()).compatibleHelp("创建项目")
                    }.padding(.horizontal, 9).padding(.top, 10).padding(.bottom, 3)
                    ForEach(Array(store.library.projects.enumerated()), id: \.element.id) { index, project in
                        if query.isEmpty || project.name.localizedCaseInsensitiveContains(query) {
                            row(project.name, "folder", store.library.projectIndex == index) {
                                store.select(index); query = ""
                            }
                        }
                    }
                    Text("最近").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                        .padding(.horizontal, 9).padding(.top, 17).padding(.bottom, 3)
                    ForEach(Array(chatResults.enumerated()), id: \.element.chat.id) { _, result in
                        row(result.chat.title, "bubble.left",
                            store.library.projectIndex == result.projectIndex && store.library.chatIndex == result.chatIndex) {
                            store.select(result.projectIndex, chat: result.chatIndex)
                            query = ""
                        }
                    }
                }
            }
            Divider()
            row(store.status, "person.crop.circle", false) { chooseLogin() }
        }.padding(.horizontal, 10).padding(.vertical, 12).frame(width: 252).background(Color(NSColor.controlBackgroundColor))
            .disabled(store.busy)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.project.name).font(.title).lineLimit(1)
                Button("重命名") { nameProject(create: false) }
                Spacer()
                Button("完成") { store.save(); settings = false }
            }
            Group {
            folders
            Divider()
            TextField("模型 ID（留空使用 Codex 默认模型）", text: $store.project.model)
            Text("项目指令").font(.headline)
            MultilineEditor(text: $store.project.instructions).frame(height: 80)
                .border(Color.secondary.opacity(0.25))
            Button(action: { showPermissions.toggle() }) {
                HStack {
                    Text("权限")
                    Spacer()
                    Text(store.project.access.rawValue).foregroundColor(.secondary)
                    CompatibleSymbol("chevron.down")
                }
            }.buttonStyle(PlainButtonStyle())
                .popover(isPresented: $showPermissions) { SelectionPanel { accessMenu } }
            Text(store.project.access.explanation).foregroundColor(.secondary)
            }
            if store.project.access != .full {
                Toggle("允许命令联网", isOn: $store.project.network)
            }
            Spacer()
            HStack {
                Button("移除项目") { settings = false; store.remove(project: true) }
                Button("移除当前对话") { settings = false; store.remove(project: false) }
                Spacer()
                Button("切换登录方式") { chooseLogin() }
            }
        }.padding(24).frame(width: 600, height: 560)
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
                     hint: store.running ? (!store.canSteer ? "输入下一条消息，回车排队…" : "继续补充指令，或排队等下一轮…") : "输入消息，Shift + 回车换行…") {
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
                        .compatibleHelp(store.running ? (!store.canSteer ? "排队（回车）" : "追加到当前任务（回车）") : "发送（回车）")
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
    static func == (lhs: Message, rhs: Message) -> Bool { lhs.width == rhs.width && lhs.entry == rhs.entry }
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
                if entry.text.utf8.count > 1500 {
                    LongReply(text: entry.text, width: width).frame(width: width).fixedSize(horizontal: false, vertical: true)
                } else {
                    content.lineSpacing(ChatTypography.spacing)
                }
                FileActions(entry: entry)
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
    let store: Workspace = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let current = support.appendingPathComponent("ChatGptView")
        // Preserve absolute paths in existing conversations and attachments.
        let legacy = support.appendingPathComponent("ChatDesk")
        let useLegacy = !FileManager.default.fileExists(atPath: current.appendingPathComponent("projects.json").path)
            && FileManager.default.fileExists(atPath: legacy.appendingPathComponent("projects.json").path)
        return Workspace(root: useLegacy ? legacy : current)
    }()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "ChatGptView"
        window.contentView = NSHostingView(rootView: Desk(store: store))
        window.minSize = NSSize(width: 740, height: 530)
        window.center()
        window.setFrameAutosaveName("ChatGptViewNative")
        window.isReleasedWhenClosed = false
        let menu = NSMenu()
        NSApp.mainMenu = menu
        let appMenu = NSMenu()
        menu.addItem(withTitle: "ChatGptView", action: nil, keyEquivalent: "").submenu = appMenu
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
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { store.stop(); store.flush() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
