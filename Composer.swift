import SwiftUI

enum ChatTypography {
    static let size = NSFont.systemFontSize
    static let spacing: CGFloat = 3
    static let color = NSColor.labelColor
    static let font = NSFont.systemFont(ofSize: size)
}

extension View {
    func chatTextStyle() -> some View {
        font(.system(size: ChatTypography.size)).foregroundColor(Color(ChatTypography.color))
    }

    @ViewBuilder func compatibleHelp(_ text: String) -> some View {
        if #available(macOS 11.0, *) {
            help(text)
        } else {
            self
        }
    }
}

struct CompatibleSymbol: View {
    let name: String
    let fallback: String

    init(_ name: String, fallback: String? = nil) {
        self.name = name
        self.fallback = fallback ?? Self.fallbacks[name] ?? "•"
    }

    @ViewBuilder var body: some View {
        if #available(macOS 11.0, *) {
            Image(systemName: name)
        } else {
            Text(fallback)
        }
    }

    private static let fallbacks: [String: String] = [
        "folder": "▰", "bubble.left": "◌", "circle.hexagongrid.fill": "●",
        "chevron.down": "⌄", "square.and.pencil": "↗", "plus": "+",
        "folder.badge.plus": "+", "paperclip": "⌁", "stop.fill": "■",
        "arrow.up.circle.fill": "↑", "sidebar.left": "☰",
        "slider.horizontal.3": "☷", "doc.on.doc": "▣", "arrow.down": "↓",
        "chevron.right": "›"
    ]
}

final class ComposerTextView: NSTextView {
    var receiveFiles: (([URL]) -> Void)?
    var receiveImage: ((Data) -> Void)?
    var resize: ((CGFloat) -> Void)?
    private var measuredHeight: CGFloat = 0

    func measure() {
        guard let layout = layoutManager, let container = textContainer, bounds.width > 0 else { return }
        layout.ensureLayout(for: container)
        let bottom = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
        let height = min(200, max(66, ceil(bottom + textContainerInset.height * 2)))
        guard measuredHeight != height else { return }
        measuredHeight = height
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.window != nil else { return }
            self.resize?(self.measuredHeight)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let previous = frame.width
        super.setFrameSize(newSize)
        if previous != newSize.width { DispatchQueue.main.async { [weak self] in self?.measure() } }
    }

    private func files(_ board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender.draggingPasteboard).isEmpty ? super.draggingEntered(sender) : .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender.draggingPasteboard).isEmpty ? super.draggingUpdated(sender) : .copy
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender.draggingPasteboard)
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        receiveFiles?(urls)
        return true
    }

    override func paste(_ sender: Any?) {
        if !pasteAttachment(from: .general) { super.paste(sender) }
    }

    func pasteAttachment(from board: NSPasteboard) -> Bool {
        let urls = files(board)
        if !urls.isEmpty { receiveFiles?(urls); return true }
        if let png = board.data(forType: .png) { receiveImage?(png); return true }
        if let data = board.data(forType: .tiff), let image = NSBitmapImageRep(data: data),
           let png = image.representation(using: .png, properties: [:]) {
            receiveImage?(png)
            return true
        }
        return false
    }

    var hint = "" {
        didSet { if oldValue != hint { needsDisplay = true } }
    }

    var showsHint: Bool { string.isEmpty && !hasMarkedText() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsHint else { return }
        let origin = textContainerOrigin
        let point = NSPoint(x: origin.x + (textContainer?.lineFragmentPadding ?? 0), y: origin.y)
        (hint as NSString).draw(at: point, withAttributes: [
            .font: font ?? ChatTypography.font,
            .foregroundColor: NSColor.placeholderTextColor
        ])
    }

    override func didChangeText() {
        super.didChangeText()
        measure()
        needsDisplay = true
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        needsDisplay = true
    }
}

struct Composer: NSViewRepresentable {
    @Binding var text: String
    let hint: String
    let focusRequest: UUID
    let receiveFiles: ([URL]) -> Void
    let receiveImage: (Data) -> Void
    let resize: (CGFloat) -> Void
    var submit: () -> Void

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Composer
        var lastFocus: UUID
        init(_ parent: Composer) { self.parent = parent; lastFocus = parent.focusRequest }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)), !view.hasMarkedText() else { return false }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                view.insertNewlineIgnoringFieldEditor(nil)
            } else {
                parent.text = view.string
                parent.submit()
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ComposerTextView.scrollableTextView()
        guard let view = scroll.documentView as? ComposerTextView else { return scroll }
        view.delegate = context.coordinator
        view.isRichText = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.allowsUndo = true
        view.registerForDraggedTypes(view.registeredDraggedTypes + [.fileURL])
        // Keep scrolling available without reserving a visible track in the composer.
        scroll.hasVerticalScroller = false
        view.font = ChatTypography.font
        view.textColor = ChatTypography.color
        view.textContainerInset = NSSize(width: 0, height: 5)
        view.drawsBackground = false
        scroll.drawsBackground = false
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? ComposerTextView else { return }
        view.hint = hint
        view.receiveFiles = receiveFiles
        view.receiveImage = receiveImage
        view.resize = resize
        if context.coordinator.lastFocus != focusRequest {
            context.coordinator.lastFocus = focusRequest
            DispatchQueue.main.async { [weak view] in
                guard let view = view, !view.hasMarkedText() else { return }
                view.window?.makeFirstResponder(view)
                let end = NSRange(location: (view.string as NSString).length, length: 0)
                view.setSelectedRange(end)
                view.scrollRangeToVisible(end)
            }
        }
        defer { view.measure() }
        guard !view.hasMarkedText(), view.string != text else { return }
        view.string = text
        view.needsDisplay = true
        view.undoManager?.removeAllActions(withTarget: view)
    }
}

struct MultilineEditor: NSViewRepresentable {
    @Binding var text: String

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MultilineEditor
        init(_ parent: MultilineEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        let view = NSTextView(frame: .zero)
        view.delegate = context.coordinator
        view.isRichText = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.font = ChatTypography.font
        view.string = text
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView,
              !view.hasMarkedText(), view.string != text else { return }
        view.string = text
    }
}
