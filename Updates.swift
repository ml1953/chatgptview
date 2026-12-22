import AppKit

struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
    }

    let tag_name: String
    let assets: [Asset]
    static let repository = URL(string: "https://github.com/ml1953/chatgptview/releases")!

    static func components(_ version: String) -> [Int]? {
        var digits = version[...]
        if digits.first == "v" || digits.first == "V" { digits.removeFirst() }
        var parts = [Int]()
        for part in digits.split(separator: ".", omittingEmptySubsequences: false) {
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return nil }
            parts.append(number)
        }
        guard !parts.isEmpty else { return nil }
        while parts.last == 0 { parts.removeLast() }
        return parts
    }

    func isNewer(than current: String) -> Bool? {
        guard let local = Self.components(current), let remote = Self.components(tag_name) else { return nil }
        return local.lexicographicallyPrecedes(remote)
    }

    var download: URL? {
        guard Self.components(tag_name) != nil, assets.contains(where: { $0.name == "ChatGptView.dmg" }) else { return nil }
        return Self.repository.appendingPathComponent("download/\(tag_name)/ChatGptView.dmg")
    }
}

final class UpdateChecker: NSObject {
    private let lastCheck = "lastSuccessfulReleaseCheck"
    private var checking = false
    private var manual = false

    @objc func checkNow() { check(manually: true) }

    func check(manually: Bool = false) {
        if !manually, let date = UserDefaults.standard.object(forKey: lastCheck) as? Date,
           (0..<86400).contains(Date().timeIntervalSince(date)) { return }
        manual = manual || manually
        guard !checking else { return }
        checking = true
        let url = URL(string: "https://api.github.com/repos/ml1953/chatgptview/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("ChatGptView", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            let release = status == 200 ? data.flatMap { try? JSONDecoder().decode(GitHubRelease.self, from: $0) } : nil
            DispatchQueue.main.async {
                self.finish(release, error: error?.localizedDescription ?? status.flatMap { $0 == 200 ? nil : "GitHub 返回 HTTP \($0)" })
            }
        }.resume()
    }

    private func finish(_ release: GitHubRelease?, error: String?) {
        let showResult = manual
        checking = false
        manual = false
        let alert = NSAlert()
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let release = release, let newer = release.isNewer(than: current) else {
            guard showResult else { return }
            alert.messageText = "无法检查更新"
            alert.informativeText = error ?? "无法识别版本信息。"
            alert.addButton(withTitle: "查看发布页")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(GitHubRelease.repository) }
            return
        }
        UserDefaults.standard.set(Date(), forKey: lastCheck)
        guard newer else {
            guard showResult else { return }
            alert.messageText = "没有可用更新"
            alert.informativeText = "当前版本 \(current)，GitHub 最新正式版 \(release.tag_name)。"
            alert.runModal()
            return
        }
        alert.messageText = "发现新版本 ChatGptView \(release.tag_name)"
        alert.informativeText = "当前版本 \(current)。下载后，请等待任务完成，退出应用，打开 DMG 并将新版拖到“应用程序”中替换旧版。"
        let page = GitHubRelease.repository.appendingPathComponent("tag/\(release.tag_name)")
        if release.download != nil { alert.addButton(withTitle: "下载更新") }
        alert.addButton(withTitle: "查看发布页")
        alert.addButton(withTitle: "稍后").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(release.download ?? page)
        case .alertSecondButtonReturn where release.download != nil: NSWorkspace.shared.open(page)
        default: break
        }
    }
}
