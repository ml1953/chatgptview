#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation

struct Entry {
    var role = "Codex"
    var text: String
    var workingDirectory: String?
}
SWIFT
awk '/^enum LocalFiles / { copying = 1 } /^struct FileActions/ { exit } copying' FileActions.swift >> "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
let file = directory.appendingPathComponent("中文 空格(材料).md")
try Data("test".utf8).write(to: file)
let encoded = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
for reference in ["sandbox:" + encoded, "sandbox:" + file.path, file.absoluteString, file.path] {
    let entry = Entry(text: "[下载 Markdown 版](\(reference))", workingDirectory: directory.path)
    precondition(LocalFiles.urls(for: entry).map(\.path) == [file.path], reference)
}
for reference in ["https://example.com" + encoded, "sandbox:relative.md", "sandbox://example.com/test.md", "sandbox:/missing-file.md"] {
    precondition(LocalFiles.urls(for: Entry(text: "[下载](\(reference))", workingDirectory: directory.path)).isEmpty)
}
let duplicate = Entry(text: "[下载](sandbox:\(encoded))\n[文件](\(file.absoluteString))", workingDirectory: directory.path)
precondition(LocalFiles.urls(for: duplicate).count == 1)
print("Local file checks passed")
SWIFT
swiftc -module-cache-path "$TMPDIR/ChatGptViewModules" "$work/main.swift" -o "$work/check"
"$work/check"
