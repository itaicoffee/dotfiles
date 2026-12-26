import AppKit
import SwiftUI

/// Plain text editor with light coloring. No smart quotes, no autocorrect.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var line: Int?
    var inset = NSSize(width: 8, height: 8)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.drawsBackground = false
        view.textContainerInset = inset
        for off in [\NSTextView.isAutomaticQuoteSubstitutionEnabled, \.isAutomaticDashSubstitutionEnabled, \.isAutomaticTextReplacementEnabled,
                    \.isAutomaticSpellingCorrectionEnabled, \.isContinuousSpellCheckingEnabled, \.isAutomaticLinkDetectionEnabled] {
            view[keyPath: off] = false
        }
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        view.string = text
        Coordinator.color(view)
        if let line { DispatchQueue.main.async { Self.reveal(line, in: view) } }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        let view = scroll.documentView as! NSTextView
        if view.string != text { view.string = text; Coordinator.color(view) }
    }

    private static func reveal(_ line: Int, in view: NSTextView) {
        let s = view.string as NSString
        var at = 0
        for _ in 0..<line where at < s.length { at = NSMaxRange(s.lineRange(for: NSRange(location: at, length: 0))) }
        let range = s.lineRange(for: NSRange(location: min(at, s.length), length: 0))
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
        view.showFindIndicator(for: range)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        init(_ p: CodeEditor) { parent = p }

        func textDidChange(_ n: Notification) {
            guard let view = n.object as? NSTextView else { return }
            parent.text = view.string
            Self.color(view)
        }

        private static let rules: [(NSRegularExpression, NSColor)] = [
            (#"\b(if|then|else|elif|fi|for|while|do|done|case|esac|in|function|local|return|end|import|from|def|class|with|as|try|except|export|alias|eval|and|or|not|true|false|nil|None|True|False)\b"#, NSColor(Color.thingsPurple)),
            (#"\b(cmd|alt|ctrl|shift|fn)\b(?=[ +\-a-z]*-\s*\w+\s*:)"#, NSColor(Color.thingsPink)),
            (#"\$\{?[A-Za-z_@#?0-9]+\}?"#, NSColor(Color.thingsTeal)),
            (#""(?:[^"\\\n]|\\.)*"|'[^'\n]*'"#, NSColor(Color.thingsGreen)),
            (#"(?m)(^|\s)(#|--\s).*$"#, NSColor(Color.inkFaint)),
        ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

        static func color(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            let all = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: NSColor(Color.ink), range: all)
            for (re, color) in rules {
                re.enumerateMatches(in: storage.string, range: all) { m, _, _ in
                    if let r = m?.range { storage.addAttribute(.foregroundColor, value: color, range: r) }
                }
            }
            storage.endEditing()
        }
    }
}

/// The real file behind a pane, editable as text.
struct SourcePane: View {
    @EnvironmentObject var store: Store
    var pane: Pane
    var path: String
    @State private var text = ""
    @State private var saved = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: pane.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(pane.tint)
                Text(path).font(.system(size: 17, weight: .bold, design: .monospaced)).foregroundStyle(Color.ink)
                Spacer()
                if text != saved { Text("Edited").font(.system(size: 12)).foregroundStyle(Color.inkSoft); Pill(text: "Save", tint: .thingsBlue) { store.attempt(save) } }
            }
            .padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 12)
            Rectangle().fill(Color.hairline).frame(height: 1)
            CodeEditor(text: $text, line: store.sourceLine, inset: NSSize(width: 26, height: 14)).padding(.bottom, 44)
        }
        .onAppear { text = store.read(path) ?? ""; saved = text; store.commitHandler = save }
        .onReceive(store.objectWillChange) { _ in
            // Follow edits made elsewhere unless there is unsaved text here.
            DispatchQueue.main.async { if text == saved, let now = store.read(path), now != saved { text = now; saved = now } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .saveSource)) { _ in store.attempt(save) }
    }

    private func save() throws {
        saved = try store.saveText(path, before: saved, after: text)
        text = saved
    }
}

extension Notification.Name { static let saveSource = Notification.Name("saveSource") }
