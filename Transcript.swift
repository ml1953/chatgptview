import SwiftUI

struct Transcript: View, Equatable {
    let entries: [Entry]
    let directory: String
    let running: Bool
    let store: Workspace
    let inset: CGFloat
    let panelWidth: CGFloat
    @State private var follow = true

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
                    if follow { proxy.scrollTo("end", anchor: .bottom) }
                }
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
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .overlay(bottomButton(proxy), alignment: .bottom)
    }

    @ViewBuilder private func messages(_ rows: [ConversationRow], width: CGFloat) -> some View {
        ForEach(rows) { row in
            if row.first.isActivity {
                Activity(row: row, active: running && row.steps.last?.id == entries.last?.id).equatable()
            } else {
                Message(entry: row.first, width: width) { store.cancelQueued(row.id) }.equatable()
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
            guard let clip = enclosingScrollView?.contentView, clip.bounds.minX != 0 else { return }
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

// TextKit retains glyph layout when the same reply scrolls through the viewport.
struct LongReply: NSViewRepresentable {
    let text: String
    let width: CGFloat

    final class ReplyView: NSTextView {
        var measuredHeight: CGFloat = 1
        override var intrinsicContentSize: NSSize {
            NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight)
        }
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
    }

    func makeNSView(context: Context) -> ReplyView {
        let view = ReplyView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: ReplyView, context: Context) {
        guard let container = view.textContainer, let layout = view.layoutManager else { return }
        if view.string != text {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = ChatTypography.spacing
            view.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
                .font: ChatTypography.font, .foregroundColor: ChatTypography.color,
                .paragraphStyle: paragraph
            ]))
        }
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let height = ceil(layout.usedRect(for: container).height) + 2
        if height != view.measuredHeight {
            view.measuredHeight = height
            view.invalidateIntrinsicContentSize()
        }
    }
}
