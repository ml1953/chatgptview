#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import AppKit
enum ChatTypography {
    static let size = NSFont.systemFontSize
    static let spacing: CGFloat = 3
    static let color = NSColor.labelColor
    static let font = NSFont.systemFont(ofSize: size)
}
SWIFT
awk '/^enum MarkdownReply/ { copying = 1; print "@available(macOS 12, *)" } /^\/\/ TextKit retains/ { exit } copying' Transcript.swift >> "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
if #available(macOS 12, *) {
    let sample = """
    ## 先告诉我你的情况

    - **目标考期**，准备哪一年。
    - **学习基础**，有没有历史成绩。

    ### 3．成本计算

    | 指标 | 金额 |
    |---|---:|
    | 计划价值 PV | 100万元 |
    | 挣值 EV | 80万元 |
    | 实际成本 AC | 90万元 |

    ---

    **直接按四项背景回复。**
    """
    let output = MarkdownReply.render(sample)!
    precondition(output.string.contains("• 目标考期"))
    precondition(output.string.contains("• 学习基础"))
    precondition(!output.string.contains("**"))
    precondition(output.string.components(separatedBy: "⸻").count == 2)
    precondition(!output.string.contains("────────────"))
    let amount = (output.string as NSString).range(of: "100万元")
    let style = output.attribute(.paragraphStyle, at: amount.location, effectiveRange: nil) as! NSParagraphStyle
    precondition(style.alignment == .right)
    precondition(!style.textBlocks.isEmpty)
    let title = (output.string as NSString).range(of: "先告诉我你的情况")
    let font = output.attribute(.font, at: title.location, effectiveRange: nil) as! NSFont
    precondition(font.pointSize > ChatTypography.size)
    let directory = URL(fileURLWithPath: "/tmp/音乐 project", isDirectory: true)
    for file in ["Qixuan-demo.mp3", "试唱.command", "试唱说明.txt"] {
        let rendered = MarkdownReply.render("[打开](./" + file + ")", directory: directory)!
        let url = rendered.attribute(.link, at: 0, effectiveRange: nil) as! URL
        precondition(url.isFileURL && url.path == directory.appendingPathComponent(file).path)
    }
    for (source, file) in [
        ("[查看配置](</tmp/机器狗/application.yml#L113>)", "application.yml"),
        ("[查看源码](</tmp/机器狗/RobotRechargeCoordinator.java>)", "RobotRechargeCoordinator.java"),
        ("[下载](<file:///tmp/机器狗/导航失败日志.tar.gz>)", "导航失败日志.tar.gz"),
        ("[下载](file:///tmp/机器狗/导航失败日志.tar.gz)", "导航失败日志.tar.gz"),
        ("[下载](<sandbox:/tmp/机器狗/导航失败日志.tar.gz>)", "导航失败日志.tar.gz")
    ] {
        let rendered = MarkdownReply.render(source, directory: directory)!
        let target = rendered.attribute(.link, at: 0, effectiveRange: nil) as? URL
        precondition(target?.path == "/tmp/机器狗/" + file)
    }
    print("Markdown checks passed")
}
SWIFT
swiftc -module-cache-path "$TMPDIR/ChatGptViewModules" "$work/main.swift" -o "$work/check"
"$work/check"
