import SwiftUI
import AppKit

enum LocalFiles {
    // Markdown links, inline code, and plain paths. Consume web links as a whole.
    private static let references = try! NSRegularExpression(
        pattern: #"\]\(([^()\r\n]*(?:\([^()\r\n]*\)[^()\r\n]*)*)\)|`([^`\r\n]+)`|(?:^|[\s：（(「])((?:file:///|~/|/|\.{1,2}/)[^\s，。；、）)」`]+|(?:[\w.-]+/)*[\w.-]+\.[a-zA-Z0-9]{1,12})(?=$|[\s，。；、）)」])"#)

    static func urls(for entry: Entry) -> [URL] {
        guard let path = entry.workingDirectory else { return [] }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let changes = entry.role == "文件变更"
        var candidates: [String] = []
        if changes {
            candidates = entry.text.components(separatedBy: .newlines)
        } else {
            for line in entry.text.split(whereSeparator: { $0.isNewline }) {
                let raw = line.trimmingCharacters(in: .whitespaces)
                if raw.contains(" ") && (raw.hasPrefix("/") || raw.hasPrefix("~/") || raw.hasPrefix("./")) {
                    candidates.append(raw)
                }
            }
            let source = entry.text as NSString
            for match in references.matches(in: entry.text, range: NSRange(location: 0, length: source.length)) {
                for i in 1..<match.numberOfRanges where match.range(at: i).location != NSNotFound {
                    var value = source.substring(with: match.range(at: i))
                    if i == 1 {
                        if value.hasPrefix("<") {
                            value.removeFirst()
                            if value.hasSuffix(">") { value.removeLast() }
                        }
                        if !value.contains("://"), let line = value.range(of: #"#L[0-9]+(?:-L[0-9]+)?$"#, options: .regularExpression) {
                            value.removeSubrange(line)
                        }
                        if !value.hasPrefix("file:") { value = value.removingPercentEncoding ?? value }
                    }
                    candidates.append(value)
                }
            }
        }
        var seen = Set<String>()
        return candidates.compactMap { value in
            guard !value.isEmpty, value.utf8.count < 4096, !value.contains("\0") else { return nil }
            let url: URL
            if !changes && value.hasPrefix("file:///") {
                guard let file = URL(string: value), file.isFileURL else { return nil }
                url = file
            } else {
                var path = value
                if !changes && path.hasPrefix("sandbox:") {
                    path = String(path.dropFirst("sandbox:".count))
                    guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
                }
                if !changes && path.contains("://") { return nil }
                let local = (path as NSString).expandingTildeInPath
                url = URL(fileURLWithPath: local, isDirectory: false, relativeTo: directory).absoluteURL
            }
            guard seen.insert(url.path).inserted, isFile(url) else { return nil }
            return url
        }
    }

    static func isFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    static func saveCopy(_ source: URL, to target: URL) throws {
        let manager = FileManager.default
        guard source.resolvingSymlinksInPath() != target.resolvingSymlinksInPath() else { return }
        if !manager.fileExists(atPath: target.path) {
            try manager.copyItem(at: source, to: target)
            return
        }
        guard isFile(target) else { throw CocoaError(.fileWriteFileExists) }
        let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: target, create: true)
        defer { try? manager.removeItem(at: staging) }
        let copy = staging.appendingPathComponent(target.lastPathComponent)
        try manager.copyItem(at: source, to: copy)
        _ = try manager.replaceItemAt(target, withItemAt: copy)
    }
}

struct FileActions: View {
    let entry: Entry

    var body: some View {
        ForEach(LocalFiles.urls(for: entry), id: \.path) { url in
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(verbatim: url.path).font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle).compatibleHelp(url.path)
                HStack(spacing: 8) {
                    Button("打开文件") {
                        guard available(url) else { return }
                        if !NSWorkspace.shared.open(url) { error("无法打开文件", url.path) }
                    }
                    Button("另存为…") { save(url) }
                    Button("在 Finder 中显示") {
                        if available(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                }.font(.callout).buttonStyle(DefaultButtonStyle())
            }
            .foregroundColor(.primary).padding(10)
            .background(Color.primary.opacity(0.05)).cornerRadius(9)
        }
    }

    private func available(_ url: URL) -> Bool {
        // Recheck the path in case the file moved since the row was drawn.
        if LocalFiles.isFile(URL(fileURLWithPath: url.path)) { return true }
        error("文件已移动或无法访问", url.path)
        return false
    }

    private func save(_ url: URL) {
        guard available(url) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do { try LocalFiles.saveCopy(url, to: target) }
        catch { self.error("另存为失败", error.localizedDescription) }
    }

    private func error(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}
