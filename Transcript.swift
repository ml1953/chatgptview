import SwiftUI

struct Transcript: View, Equatable {
    let entries: [Entry]
    let directory: String
    let running: Bool
    let store: Workspace
    let inset: CGFloat
    let panelWidth: CGFloat
    @State private var follow = true
    @State private var scrollJob: DispatchWorkItem?
    @State private var initialScrollAttempts = 0

    static func == (lhs: Transcript, rhs: Transcript) -> Bool {
        lhs.directory == rhs.directory && lhs.panelWidth == rhs.panelWidth && lhs.inset == rhs.inset && lhs.running == rhs.running && lhs.entries == rhs.entries
    }

    var body: some View {
        let rows = ConversationRow.group(entries, directory: directory)
        if #available(macOS 11.0, *) {
            modernBody(rows: rows)
        } else {
            legacyBody(rows: rows)
        }
    }

    @available(macOS 11.0, *)
    private func modernBody(rows: [ConversationRow]) -> some View {
        ScrollViewReader { proxy in
            conversationScroll(proxy, rows: rows)
                .onChange(of: entries.last) { entry in
                    if entry?.role == "你" { follow = true }
                    guard follow else { return }
                    scrollJob?.cancel()
                    let job = DispatchWorkItem { proxy.scrollTo("end", anchor: .bottom) }
                    scrollJob = job
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: job)
                }
                .onDisappear { scrollJob?.cancel() }
        }
    }

    private func legacyBody(rows: [ConversationRow]) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            let scrollbar = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            let width = max(1, panelWidth - inset - max(inset, scrollbar + 2))
            VStack(alignment: .leading, spacing: 18) { messages(rows, width: width) }
                .frame(width: width, alignment: .leading)
                .padding(.leading, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 24)
                .background(ScrollTracker(follow: $follow))
        }.frame(width: panelWidth, alignment: .leading)
    }

    @available(macOS 11.0, *)
    private func conversationScroll(_ proxy: ScrollViewProxy, rows: [ConversationRow]) -> some View {
            ScrollView(.vertical, showsIndicators: true) {
                let scrollbar = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
                let width = max(1, panelWidth - inset - max(inset, scrollbar + 2))
                Group {
                    if rows.count < 45 {
                        VStack(alignment: .leading, spacing: 18) { messages(rows, width: width) }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 18) { messages(rows, width: width) }
                    }
                }
                .frame(width: width, alignment: .leading)
                .padding(.leading, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 24)
                .background(ScrollTracker(follow: $follow))
            }
            .frame(width: panelWidth, alignment: .leading)
            .onAppear {
                follow = true
                initialScrollAttempts = 0
                scrollToLatest(proxy)
            }
            .overlay(bottomButton(proxy), alignment: .bottom)
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        guard initialScrollAttempts < 6 else { return }
        initialScrollAttempts += 1
        scrollJob?.cancel()
        let delay: TimeInterval = initialScrollAttempts == 1 ? 0.01 : 0.12
        let job = DispatchWorkItem {
            follow = true
            proxy.scrollTo("end", anchor: .bottom)
            scrollToLatest(proxy)
        }
        scrollJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    @ViewBuilder private func messages(_ rows: [ConversationRow], width: CGFloat) -> some View {
        ForEach(rows) { row in
            if row.first.isActivity {
                Activity(row: row, active: running && row.steps.last?.id == entries.last?.id).equatable()
            } else {
                Message(fallbackDirectory: store.projectDataDirectory, entry: row.first, width: width) { store.cancelQueued(row.id) }.equatable()
            }
        }
        Color.clear.frame(height: 2).id("end")
    }

    @available(macOS 11.0, *)
    @ViewBuilder private func bottomButton(_ proxy: ScrollViewProxy) -> some View {
        if !follow {
            Button(action: {
                follow = true
                proxy.scrollTo("end", anchor: .bottom)
            }) {
                CompatibleSymbol("arrow.down")
                    .padding(9).background(Color(NSColor.controlBackgroundColor))
                    .clipShape(Circle()).shadow(color: .black.opacity(0.15), radius: 3)
            }.buttonStyle(PlainButtonStyle()).compatibleHelp("回到最新消息").padding(8)
        }
    }
}

// Observe user scrolling only. Text growth also changes the clip view bounds.
private struct ScrollTracker: NSViewRepresentable {
    @Binding var follow: Bool

    final class Probe: NSView {
        var follow: Binding<Bool>?
        private var isResettingHorizontalOffset = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard window != nil, let scroll = enclosingScrollView else { return }
            scroll.contentView.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(resetHorizontalOffset),
                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
            for name in [NSScrollView.didLiveScrollNotification, NSScrollView.didEndLiveScrollNotification] {
                center.addObserver(self, selector: #selector(scrolled), name: name, object: scroll)
            }
        }

        // AppKit can retain a horizontal offset while the document reflows on resize.
        @objc func resetHorizontalOffset() {
            guard !isResettingHorizontalOffset,
                  let clip = enclosingScrollView?.contentView, clip.bounds.minX != 0 else { return }
            // setBoundsOrigin posts this notification synchronously. Do not re-enter.
            isResettingHorizontalOffset = true
            defer { isResettingHorizontalOffset = false }
            clip.setBoundsOrigin(NSPoint(x: 0, y: clip.bounds.minY))
        }

        @objc func scrolled() {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            let visible = scroll.documentVisibleRect
            let distance = document.isFlipped ? document.bounds.maxY - visible.maxY : visible.minY
            let nearBottom = distance < 32
            if follow?.wrappedValue != nearBottom { follow?.wrappedValue = nearBottom }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.follow = $follow }
}

@available(macOS 12, *)
enum MarkdownReply {
    private static let destinations = try! NSRegularExpression(pattern: #"\]\((<[^>\n]+>|[^()\s]+)\)"#)

    static func render(_ source: String, directory: URL? = nil, fallback: URL? = nil) -> NSAttributedString? {
        let prepared = NSMutableString(string: source)
        if let directory = directory {
            for match in destinations.matches(in: source, range: NSRange(location: 0, length: prepared.length)).reversed() {
                let range = match.range(at: 1)
                var path = prepared.substring(with: range)
                if path.hasPrefix("<") {
                    path.removeFirst()
                    if path.hasSuffix(">") { path.removeLast() }
                }
                guard !path.hasPrefix("#"), !path.hasPrefix("//") else { continue }
                var isFileURL = false
                if path.hasPrefix("file://") {
                    path = String(path.dropFirst("file://".count))
                    if path.hasPrefix("localhost/") { path.removeFirst("localhost/".count) }
                    isFileURL = true
                } else if path.hasPrefix("sandbox:/") && !path.hasPrefix("sandbox://") {
                    path = String(path.dropFirst(8))
                }
                if !path.contains("://"), let line = path.range(of: #"#L[0-9]+(?:-L[0-9]+)?$"#, options: .regularExpression) {
                    path.removeSubrange(line)
                }
                if !isFileURL, path.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*:"#, options: .regularExpression) != nil { continue }
                path = path.removingPercentEncoding ?? path
                var url = URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL
                if !path.hasPrefix("/"), !FileManager.default.fileExists(atPath: url.path), let fallback = fallback {
                    let candidate = fallback.appendingPathComponent(path).standardizedFileURL
                    if FileManager.default.fileExists(atPath: candidate.path) { url = candidate }
                }
                prepared.replaceCharacters(in: range, with: url.absoluteString)
            }
        }
        guard let markdown = try? AttributedString(markdown: prepared as String, options: .init(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible), baseURL: directory) else { return nil }
        let result = NSMutableAttributedString(string: "")
        var previousBlock: Int?
        var tables: [Int: NSTextTable] = [:]
        for run in markdown.runs {
            let components = run.presentationIntent?.components ?? []
            let block = components.first?.identity
            let newBlock = block != previousBlock
            if newBlock && result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = ChatTypography.spacing
            paragraph.paragraphSpacing = 8
            var font = ChatTypography.font
            var color = ChatTypography.color
            var prefix = ""
            var ordered = false
            var code = false
            var traits: NSFontTraitMask = []
            for component in components.reversed() {
                switch component.kind {
                case .header(let level):
                    font = .boldSystemFont(ofSize: ChatTypography.size + CGFloat(max(1, 7 - level)) * 2)
                    paragraph.paragraphSpacingBefore = 8
                case .orderedList: ordered = true
                case .unorderedList: ordered = false
                case .listItem(let ordinal):
                    prefix += ordered ? "\(ordinal). " : "• "
                    paragraph.headIndent += 20
                    paragraph.firstLineHeadIndent = max(0, paragraph.headIndent - 20)
                case .blockQuote:
                    paragraph.headIndent += 16
                    paragraph.firstLineHeadIndent += 16
                    color = .secondaryLabelColor
                case .codeBlock:
                    code = true
                    font = .monospacedSystemFont(ofSize: ChatTypography.size, weight: .regular)
                    paragraph.headIndent = 8
                    paragraph.firstLineHeadIndent = 8
                case .table(let columns):
                    if tables[component.identity] == nil {
                        let table = NSTextTable()
                        table.numberOfColumns = columns.count
                        tables[component.identity] = table
                    }
                case .tableHeaderRow: traits.insert(.boldFontMask)
                default: break
                }
            }
            var row = 0
            for component in components {
                if case .tableRow(let index) = component.kind { row = index }
            }
            for component in components {
                if case .tableCell(let column) = component.kind,
                   let tableID = components.first(where: { if case .table = $0.kind { return true }; return false })?.identity,
                   let table = tables[tableID] {
                    let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                    cell.setWidth(5, type: .absoluteValueType, for: .padding)
                    cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                    cell.setBorderColor(.separatorColor)
                    paragraph.textBlocks = [cell]
                    for parent in components {
                        if case .table(let columns) = parent.kind, columns.indices.contains(column) {
                            switch columns[column].alignment {
                            case .center: paragraph.alignment = .center
                            case .right: paragraph.alignment = .right
                            default: paragraph.alignment = .left
                            }
                        }
                    }
                }
            }
            let inline = run.inlinePresentationIntent ?? []
            if inline.contains(.stronglyEmphasized) { traits.insert(.boldFontMask) }
            if inline.contains(.emphasized) { traits.insert(.italicFontMask) }
            if inline.contains(.code) { font = .monospacedSystemFont(ofSize: ChatTypography.size, weight: .regular) }
            font = NSFontManager.shared.convert(font, toHaveTrait: traits)
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color, .paragraphStyle: paragraph
            ]
            if code || inline.contains(.code) { attributes[.backgroundColor] = NSColor.quaternaryLabelColor }
            if inline.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                if link.scheme == "sandbox", link.host == nil, link.path.hasPrefix("/") {
                    attributes[.link] = URL(fileURLWithPath: link.path)
                } else {
                    attributes[.link] = link.absoluteURL
                }
                attributes[.foregroundColor] = NSColor.linkColor
            }
            let text = (newBlock ? prefix : "") + String(markdown[run.range].characters)
            result.append(NSAttributedString(string: text, attributes: attributes))
            previousBlock = block
        }
        return result
    }
}

// TextKit retains glyph layout when the same reply scrolls through the viewport.
struct LongReply: NSViewRepresentable {
    let directory: URL?
    let fallback: URL
    let text: String
    let width: CGFloat

    final class ReplyView: NSTextView {
        var directory: URL?
        var source: String?
        var measuredWidth: CGFloat = 0
        var measuredHeight: CGFloat = 1
        override var intrinsicContentSize: NSSize {
            NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight)
        }
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleRedraw()
        }

        func scheduleRedraw() {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.window != nil else { return }
                self.needsDisplay = true
                self.layer?.setNeedsDisplay()
                self.displayIfNeeded()
            }
        }
    }

    private func render(_ view: ReplyView) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = ChatTypography.spacing
        let plain = NSAttributedString(string: text, attributes: [
            .font: ChatTypography.font, .foregroundColor: ChatTypography.color,
            .paragraphStyle: paragraph
        ])
        if #available(macOS 12, *) {
            view.textStorage?.setAttributedString(MarkdownReply.render(text, directory: directory, fallback: fallback) ?? plain)
        } else {
            view.textStorage?.setAttributedString(plain)
        }
        view.source = text
        view.directory = directory
        view.scheduleRedraw()
    }

    private func measure(_ view: ReplyView, invalidate: Bool) {
        guard let container = view.textContainer, let layout = view.layoutManager else { return }
        container.containerSize = NSSize(width: max(1, width), height: CGFloat.greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let height = max(1, ceil(layout.usedRect(for: container).height) + 2)
        view.measuredWidth = width
        view.needsDisplay = true
        view.scheduleRedraw()
        guard abs(height - view.measuredHeight) > 0.5 else { return }
        view.measuredHeight = height
        if invalidate { view.invalidateIntrinsicContentSize() }
        view.scheduleRedraw()
    }

    func makeNSView(context: Context) -> ReplyView {
        let view = ReplyView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // LazyVStack asks for the height before updateNSView runs. Measure once now.
        render(view)
        measure(view, invalidate: false)
        // If the off-screen measurement was not usable, updateNSView will retry.
        view.measuredWidth = 0
        return view
    }

    func updateNSView(_ view: ReplyView, context: Context) {
        if view.source != text || view.directory != directory {
            render(view)
            view.measuredWidth = 0
        }
        guard view.measuredWidth != width else { return }
        measure(view, invalidate: true)
    }
}
