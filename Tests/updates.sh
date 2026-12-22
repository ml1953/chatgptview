#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
func check(_ tag: String, _ current: String, _ expected: Bool?) {
    let release = GitHubRelease(tag_name: tag, assets: [])
    precondition(release.isNewer(than: current) == expected)
    precondition(release.download == nil)
}
check("1.0", "0.9", true)
check("1.0", "1.2", false)
check("v2.0.0", "2.0", false)
check("1.10", "1.9", true)
check("10.0", "9.9", true)
check("2.0-beta", "1.0", nil)
check("2..0", "1.0", nil)
let json = #"{"tag_name":"2.0","assets":[{"name":"ChatGptView.dmg"}]}"#
let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
precondition(release.isNewer(than: "1.2") == true)
precondition(release.download?.absoluteString == "https://github.com/ml1953/chatgptview/releases/download/2.0/ChatGptView.dmg")
print("Update checks passed")
SWIFT
swiftc -module-cache-path "$TMPDIR/ChatGptViewModules" Updates.swift "$work/main.swift" -o "$work/check"
"$work/check"
