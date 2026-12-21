import SwiftUI

extension Entry {
    var isActivity: Bool {
        switch role {
        case "执行中", "准备修改", "文件变更", "文件修改失败", "进度", "命令", "命令失败": return true
        default: return role.hasPrefix("命令 · 退出码 ")
        }
    }

    var failed: Bool {
        if role == "文件修改失败" || role == "命令失败" { return true }
        return role.hasPrefix("命令 · 退出码 ") && role != "命令 · 退出码 0"
    }
}

struct ConversationRow: Identifiable, Equatable {
    let first: Entry
    var steps: [Entry]
    var id: UUID { first.id }

    static func group(_ entries: [Entry], directory: String) -> [ConversationRow] {
        var rows: [ConversationRow] = []
        for var entry in entries {
            if entry.workingDirectory == nil { entry.workingDirectory = directory }
            if entry.isActivity, let last = rows.indices.last, rows[last].first.isActivity {
                rows[last].steps.append(entry)
            } else {
                rows.append(ConversationRow(first: entry, steps: entry.isActivity ? [entry] : []))
            }
        }
        for index in rows.indices where rows[index].first.isActivity {
            rows[index].summary = rows[index].makeSummary()
        }
        return rows
    }

    private(set) var summary = ""

    private func makeSummary() -> String {
        let commands = steps.filter { $0.role.hasPrefix("命令") || $0.role == "执行中" }.count
        let files = Set(steps.filter { $0.role == "文件变更" }.flatMap { $0.text.split(separator: "\n") })
        let failures = steps.filter { $0.failed }.count
        var parts: [String] = []
        if commands > 0 { parts.append("\(commands) 条命令") }
        if !files.isEmpty { parts.append("修改了 \(files.count) 个文件") }
        if failures > 0 { parts.append("\(failures) 项未成功") }
        return parts.joined(separator: " · ")
    }
}

struct Activity: View, Equatable {
    static func == (lhs: Activity, rhs: Activity) -> Bool { lhs.active == rhs.active && lhs.row == rhs.row }
    let row: ConversationRow
    let active: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { expanded.toggle() }) {
                HStack(spacing: 7) {
                    CompatibleSymbol("chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    if active {
                        Text(row.steps.last?.role == "准备修改" ? "正在修改文件" : "处理中")
                    }
                    if !row.summary.isEmpty {
                        Text(row.summary).lineLimit(1)
                    } else if !active {
                        Text("处理过程")
                    }
                    if !expanded, let last = row.steps.last, last.role == "进度" {
                        Text(verbatim: last.text).lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(.system(size: 13)).foregroundColor(.secondary)
                .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .compatibleHelp(expanded ? "收起执行详情" : "查看操作和命令输出")
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(row.steps) { step in
                        ActivityStep(step: step)
                    }
                }.padding(.leading, 15)
                    .overlay(Rectangle().fill(Color.secondary.opacity(0.22)).frame(width: 1), alignment: .leading)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ActivityStep: View {
    let step: Entry
    @State private var showOutput = false
    var body: some View {
        let long = step.text.utf8.count > 75 || step.text.contains("\n")
        let display = showOutput ? step.text : String(step.text.prefix(240))
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(step.role).font(.caption).foregroundColor(step.failed ? .orange : .secondary)
                Spacer()
                if long {
                    Button(showOutput ? "收起" : "查看全文") { showOutput.toggle() }
                }
                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(step.text, forType: .string)
                }) { CompatibleSymbol("doc.on.doc") }.compatibleHelp("复制详情")
            }.buttonStyle(PlainButtonStyle()).font(.caption)
            if step.role == "文件变更" { FileActions(entry: step) }
            if #available(macOS 12, *) {
                Text(verbatim: display).textSelection(.enabled).lineLimit(showOutput ? nil : 3)
            } else {
                Text(verbatim: display).lineLimit(showOutput ? nil : 3)
            }
        }
        .font(step.role == "进度" ? .callout : .system(.caption, design: .monospaced))
        .foregroundColor(.secondary)
    }
}
