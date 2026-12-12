import SwiftUI

/// The in-app C++ editor: live highlighting, autocomplete, auto-indent, bracket pairing,
/// ⌘/ to comment, Tab to indent. Line numbers on the Mac; a symbol + suggestion bar on iOS.
struct CodeEditor: View {
    @Binding var text: String

    var body: some View {
        PlatformCodeEditor(text: $text)
            .background(Color(CppSyntax.background))
            .clipShape(.rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
            .environment(\.colorScheme, .dark)
    }
}

#if os(macOS)
import AppKit

private struct PlatformCodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        layout.addTextContainer(container)

        let tv = CodeTextView(frame: .zero, textContainer: container)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = true
        tv.autoresizingMask = []
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.font = CppSyntax.font()
        tv.textColor = CppSyntax.foreground
        tv.backgroundColor = CppSyntax.background
        tv.insertionPointColor = CppSyntax.cursor
        tv.selectedTextAttributes = [.backgroundColor: NSColor(red: 0.25, green: 0.3, blue: 0.55, alpha: 1)]
        tv.textContainerInset = NSSize(width: 6, height: 10)
        tv.typingAttributes = CppSyntax.baseAttributes
        tv.delegate = context.coordinator
        tv.string = text
        CppSyntax.highlight(storage)

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = CppSyntax.background

        let ruler = LineNumberRuler(textView: tv, scrollView: scroll)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak ruler] _ in
            MainActor.assumeIsolated { ruler?.needsDisplay = true }
        }
        context.coordinator.textView = tv
        context.coordinator.ruler = ruler
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = context.coordinator.textView, tv.string != text else { return }
        let sel = tv.selectedRange()
        tv.string = text
        if let storage = tv.textStorage { CppSyntax.highlight(storage) }
        let len = (text as NSString).length
        tv.setSelectedRange(NSRange(location: min(sel.location, len), length: 0))
        context.coordinator.ruler?.needsDisplay = true
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        weak var textView: CodeTextView?
        weak var ruler: LineNumberRuler?
        private var lastTyped = ""
        private var reentrant = false

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            if let storage = tv.textStorage { CppSyntax.highlight(storage) }
            tv.typingAttributes = CppSyntax.baseAttributes
            text.wrappedValue = tv.string
            ruler?.needsDisplay = true
            // Pop up completions while typing an identifier.
            if lastTyped.count == 1, let c = lastTyped.first, CppSyntax.isIdentifierChar(c), !c.isNumber,
               currentWordPrefix(tv).count >= 2 {
                DispatchQueue.main.async { [weak tv] in tv?.complete(nil) }
            }
            lastTyped = ""
        }

        func textView(_ tv: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard !reentrant, let s = replacementString else { return true }
            lastTyped = s
            let ns = tv.string as NSString
            let next = range.location < ns.length ? ns.substring(with: NSRange(location: range.location, length: 1)) : ""

            // Typing a closer that's already there: just step over it.
            if range.length == 0, CppSyntax.closers.contains(s), next == s {
                tv.setSelectedRange(NSRange(location: range.location + 1, length: 0))
                return false
            }
            // Auto-pair brackets and quotes.
            if let close = CppSyntax.pairs[s], range.length == 0,
               next.isEmpty || next.first!.isWhitespace || CppSyntax.closers.contains(next) || next == ";" {
                if (s == "'" || s == "\""), range.location > 0,
                   let prev = ns.substring(with: NSRange(location: range.location - 1, length: 1)).first,
                   CppSyntax.isIdentifierChar(prev) {
                    return true
                }
                insert(s + close, in: tv, range: range, cursor: 1)
                return false
            }
            return true
        }

        func textView(_ tv: NSTextView, doCommandBy selector: Selector) -> Bool {
            let ns = tv.string as NSString
            let range = tv.selectedRange()
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                let (s, cursor) = CppSyntax.newline(in: ns, at: range.location)
                insert(s, in: tv, range: range, cursor: cursor)
                return true
            case #selector(NSResponder.insertTab(_:)):
                if range.length > 0 { shiftLines(tv, by: 1); return true }
                insert(CppSyntax.indentUnit, in: tv, range: range, cursor: CppSyntax.indentUnit.count)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                shiftLines(tv, by: -1)
                return true
            case #selector(NSResponder.deleteBackward(_:)):
                // Delete an empty bracket pair together.
                if range.length == 0, range.location > 0, range.location < ns.length {
                    let pair = ns.substring(with: NSRange(location: range.location - 1, length: 2))
                    if ["()", "[]", "{}", "\"\"", "''"].contains(pair) {
                        insert("", in: tv, range: NSRange(location: range.location - 1, length: 2), cursor: 0)
                        return true
                    }
                }
                return false
            default:
                return false
            }
        }

        func textView(_ tv: NSTextView, completions words: [String], forPartialWordRange range: NSRange,
                      indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            let prefix = (tv.string as NSString).substring(with: range)
            index?.pointee = 0
            return CppSyntax.completions(for: prefix, in: tv.string)
        }

        private func currentWordPrefix(_ tv: NSTextView) -> String {
            let ns = tv.string as NSString
            var i = tv.selectedRange().location
            var chars: [Character] = []
            while i > 0, let c = ns.substring(with: NSRange(location: i - 1, length: 1)).first, CppSyntax.isIdentifierChar(c) {
                chars.insert(c, at: 0)
                i -= 1
            }
            return String(chars)
        }

        private func insert(_ s: String, in tv: NSTextView, range: NSRange, cursor: Int) {
            reentrant = true
            defer { reentrant = false }
            if tv.shouldChangeText(in: range, replacementString: s) {
                tv.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: s, attributes: CppSyntax.baseAttributes))
                tv.didChangeText()
                tv.setSelectedRange(NSRange(location: range.location + cursor, length: 0))
            }
        }

        private func shiftLines(_ tv: NSTextView, by direction: Int) {
            let ns = tv.string as NSString
            let lines = ns.lineRange(for: tv.selectedRange())
            let block = ns.substring(with: lines)
            let changed = block.components(separatedBy: "\n").enumerated().map { i, line -> String in
                if direction > 0 { return line.isEmpty ? line : CppSyntax.indentUnit + line }
                let n = min(4, line.prefix { $0 == " " }.count)
                return String(line.dropFirst(n))
            }.joined(separator: "\n")
            insert(changed, in: tv, range: lines, cursor: 0)
            tv.setSelectedRange(NSRange(location: lines.location, length: (changed as NSString).length))
        }
    }
}

/// NSTextView with ⌘/ to toggle comments.
final class CodeTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "/" {
            let (range, replacement) = CppSyntax.toggleComment(in: string as NSString, range: selectedRange())
            if shouldChangeText(in: range, replacementString: replacement) {
                textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: CppSyntax.baseAttributes))
                didChangeText()
                setSelectedRange(NSRange(location: range.location, length: (replacement as NSString).length))
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Line numbers in the editor gutter.
final class LineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 42
    }

    required init(coder: NSCoder) { fatalError() }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        CppSyntax.gutter.setFill()
        bounds.fill()
        guard let tv = textView, let lm = tv.layoutManager, let container = tv.textContainer else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                                                    .foregroundColor: CppSyntax.lineNumber]
        let text = tv.string as NSString
        let visible = tv.visibleRect
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: container)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)

        var line = 1
        text.enumerateSubstrings(in: NSRange(location: 0, length: min(chars.location, text.length)),
                                 options: [.byLines, .substringNotRequired]) { _, _, _, _ in line += 1 }
        func draw(_ n: Int, y: CGFloat, height: CGFloat) {
            let s = "\(n)" as NSString
            let size = s.size(withAttributes: attrs)
            let p = convert(NSPoint(x: 0, y: y), from: tv)
            s.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: p.y + (height - size.height) / 2), withAttributes: attrs)
        }
        if text.length == 0 {
            draw(1, y: tv.textContainerOrigin.y, height: CppSyntax.font().boundingRectForFont.height)
            return
        }
        var index = chars.location
        while index < NSMaxRange(chars) {
            let lineRange = text.lineRange(for: NSRange(location: index, length: 0))
            let glyph = lm.glyphIndexForCharacter(at: lineRange.location)
            let frag = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            draw(line, y: frag.minY + tv.textContainerOrigin.y, height: frag.height)
            line += 1
            index = NSMaxRange(lineRange)
        }
        if text.hasSuffix("\n"), NSMaxRange(chars) >= text.length {
            let extra = lm.extraLineFragmentRect
            draw(line, y: extra.minY + tv.textContainerOrigin.y, height: extra.height)
        }
    }
}

#else
import UIKit

private struct PlatformCodeEditor: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> CodeUITextView {
        let tv = CodeUITextView(usingTextLayoutManager: false)
        tv.backgroundColor = CppSyntax.background
        tv.tintColor = CppSyntax.cursor
        tv.font = CppSyntax.font(size: 14)
        tv.autocapitalizationType = .none
        tv.autocorrectionType = .no
        tv.spellCheckingType = .no
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.keyboardType = .asciiCapable
        tv.keyboardAppearance = .dark
        tv.alwaysBounceVertical = true
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        tv.delegate = context.coordinator
        tv.text = text
        tv.typingAttributes = CppSyntax.baseAttributes
        CppSyntax.highlight(tv.textStorage)
        let bar = KeyBar(frame: CGRect(x: 0, y: 0, width: 320, height: 46))
        bar.onKey = { [weak tv, weak coordinator = context.coordinator] key in
            guard let tv, let coordinator else { return }
            coordinator.handleKey(key, in: tv)
        }
        tv.inputAccessoryView = bar
        context.coordinator.bar = bar
        return tv
    }

    func updateUIView(_ tv: CodeUITextView, context: Context) {
        guard tv.text != text else { return }
        let sel = tv.selectedRange
        tv.text = text
        CppSyntax.highlight(tv.textStorage)
        tv.selectedRange = NSRange(location: min(sel.location, (text as NSString).length), length: 0)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        weak var bar: KeyBar?
        init(text: Binding<String>) { self.text = text }

        func textViewDidChange(_ tv: UITextView) {
            let sel = tv.selectedRange
            CppSyntax.highlight(tv.textStorage)
            tv.selectedRange = sel
            tv.typingAttributes = CppSyntax.baseAttributes
            text.wrappedValue = tv.text
            updateSuggestions(tv)
        }

        func textViewDidChangeSelection(_ tv: UITextView) { updateSuggestions(tv) }

        func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText s: String) -> Bool {
            let ns = tv.text as NSString
            let next = range.location < ns.length ? ns.substring(with: NSRange(location: range.location, length: 1)) : ""
            if s == "\n" {
                let (str, cursor) = CppSyntax.newline(in: ns, at: range.location)
                replace(tv, range, str, cursor)
                return false
            }
            if s == "\t" {
                replace(tv, range, CppSyntax.indentUnit, CppSyntax.indentUnit.count)
                return false
            }
            if range.length == 0, CppSyntax.closers.contains(s), next == s {
                tv.selectedRange = NSRange(location: range.location + 1, length: 0)
                return false
            }
            if let close = CppSyntax.pairs[s], range.length == 0,
               next.isEmpty || next.first!.isWhitespace || CppSyntax.closers.contains(next) || next == ";" {
                if (s == "'" || s == "\""), range.location > 0,
                   let prev = ns.substring(with: NSRange(location: range.location - 1, length: 1)).first,
                   CppSyntax.isIdentifierChar(prev) { return true }
                replace(tv, range, s + close, 1)
                return false
            }
            return true
        }

        func handleKey(_ key: String, in tv: UITextView) {
            if key.hasPrefix("§") {          // completion: replace the current word
                let word = String(key.dropFirst())
                let (range, _) = wordRange(tv)
                replace(tv, range, word, word.utf16.count)
            } else if key == "⇥" {
                replace(tv, tv.selectedRange, CppSyntax.indentUnit, CppSyntax.indentUnit.count)
            } else if key == "//" {
                let (range, rep) = CppSyntax.toggleComment(in: tv.text as NSString, range: tv.selectedRange)
                replace(tv, range, rep, (rep as NSString).length)
            } else if self.textView(tv, shouldChangeTextIn: tv.selectedRange, replacementText: key) {
                replace(tv, tv.selectedRange, key, key.utf16.count)
            }
        }

        private func replace(_ tv: UITextView, _ range: NSRange, _ s: String, _ cursor: Int) {
            guard let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
                  let end = tv.position(from: start, offset: range.length),
                  let r = tv.textRange(from: start, to: end) else { return }
            tv.replace(r, withText: s)          // goes through undo + textViewDidChange
            tv.selectedRange = NSRange(location: range.location + cursor, length: 0)
        }

        private func wordRange(_ tv: UITextView) -> (NSRange, String) {
            let ns = tv.text as NSString
            var i = tv.selectedRange.location
            while i > 0, let c = ns.substring(with: NSRange(location: i - 1, length: 1)).first, CppSyntax.isIdentifierChar(c) { i -= 1 }
            let r = NSRange(location: i, length: tv.selectedRange.location - i)
            return (r, ns.substring(with: r))
        }

        private func updateSuggestions(_ tv: UITextView) {
            let (_, prefix) = wordRange(tv)
            bar?.suggestions = prefix.count >= 2 ? CppSyntax.completions(for: prefix, in: tv.text, limit: 8) : []
        }
    }
}

/// UITextView with ⌘/ for hardware keyboards.
final class CodeUITextView: UITextView {
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(title: "Toggle Comment", action: #selector(toggleComment), input: "/", modifierFlags: .command)]
    }
    @objc private func toggleComment() {
        (delegate as? PlatformCodeEditor.Coordinator)?.handleKey("//", in: self)
    }
}

/// Keyboard accessory: completions, then the symbols C++ needs most.
final class KeyBar: UIInputView {
    var onKey: ((String) -> Void)?
    var suggestions: [String] = [] { didSet { if suggestions != oldValue { rebuild() } } }
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let symbols = ["⇥", "{", "}", "(", ")", "[", "]", ";", "<", ">", "=", "+", "-", "*", "/", "%", "&", "|", "!", "\"", "'", ":", "#", "//"]

    init(frame: CGRect) {
        super.init(frame: frame, inputViewStyle: .keyboard)
        autoresizingMask = .flexibleWidth
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 34),
        ])
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for s in suggestions { stack.addArrangedSubview(button(s, key: "§" + s, accent: true)) }
        for s in symbols { stack.addArrangedSubview(button(s, key: s, accent: false)) }
    }

    private func button(_ title: String, key: String, accent: Bool) -> UIButton {
        var config = accent ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        config.title = title
        config.baseBackgroundColor = accent ? UIColor(red: 0.4, green: 0.35, blue: 1, alpha: 1) : nil
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = UIFont.monospacedSystemFont(ofSize: 15, weight: accent ? .semibold : .regular)
            return a
        }
        let b = UIButton(configuration: config)
        b.addAction(UIAction { [weak self] _ in
            UIDevice.current.playInputClick()
            self?.onKey?(key)
        }, for: .touchUpInside)
        return b
    }
}
#endif
