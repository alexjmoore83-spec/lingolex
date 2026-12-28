import AppKit
import SwiftUI

extension NSAttributedString.Key {
    static let lingolexPara = NSAttributedString.Key("LingolexPara")
    static let lingolexWord = NSAttributedString.Key("LingolexWord")
}

/// A read-and-click (or edit) text view: selectable transcript where each recognised word is a playback handle.
final class TranscriptTextView: NSTextView {
    var onClickWord: ((Int, Int) -> Void)?
    var onCancelEdit: (() -> Void)?
    var clickEnabled = true
    private var hoverTracking: NSTrackingArea?

    override func cancelOperation(_ sender: Any?) {
        if isEditable, let onCancelEdit {
            onCancelEdit()
            return
        }
        super.cancelOperation(sender)
    }

    override func mouseDown(with event: NSEvent) {
        if clickEnabled, !isEditable, let (para, word) = wordRef(at: event) {
            onClickWord?(para, word)
            return
        }
        super.mouseDown(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = hoverTracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        hoverTracking = t
    }

    override func mouseMoved(with event: NSEvent) {
        if clickEnabled, !isEditable, wordRef(at: event) != nil {
            NSCursor.pointingHand.set()
        } else {
            super.mouseMoved(with: event)
            if !isEditable, wordRef(at: event) == nil { NSCursor.iBeam.set() }
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if clickEnabled, !isEditable { NSCursor.arrow.set() }
    }

    private func wordRef(at event: NSEvent) -> (Int, Int)? {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let origin = textContainerOrigin
        let inContainer = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        let gi = lm.glyphIndex(for: inContainer, in: tc)
        guard gi < lm.numberOfGlyphs else { return nil }
        var rect = lm.boundingRect(forGlyphRange: NSRange(location: gi, length: 1), in: tc)
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        guard rect.insetBy(dx: -1, dy: -1).contains(point) else { return nil }
        let ci = lm.characterIndexForGlyph(at: gi)
        guard ci < storage.length else { return nil }
        guard let para = storage.attribute(.lingolexPara, at: ci, effectiveRange: nil) as? Int,
              let word = storage.attribute(.lingolexWord, at: ci, effectiveRange: nil) as? Int else { return nil }
        return (para, word)
    }
}

struct TranscriptView: NSViewRepresentable {
    let model: AppModel
    let th: Theme
    let rev: Int
    let editing: Bool
    let nowRef: WordRef?
    let recording: Bool
    let onTextChange: (String) -> Void
    let onWordClick: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.contentView.drawsBackground = false

        let tv = TranscriptTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 480))
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.isGrammarCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.usesFontPanel = false
        tv.usesFindBar = false
        tv.textContainerInset = NSSize(width: 28, height: 14)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.containerSize = NSSize(width: 480, height: CGFloat.greatestFiniteMagnitude)
        tv.delegate = context.coordinator
        scroll.documentView = tv
        context.coordinator.textView = tv
        context.coordinator.scrollView = scroll
        tv.onClickWord = { [weak coordinator = context.coordinator] para, word in
            coordinator?.parent.onWordClick(para, word)
        }
        tv.onCancelEdit = { [weak coordinator = context.coordinator] in
            guard let c = coordinator, c.parent.editing else { return }
            c.parent.model.exitEdit()
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        tv.clickEnabled = !recording && !editing
        let needRebuild = c.lastRev != rev || c.lastEditing != editing || c.lastThemeDark != th.dark
        if needRebuild {
            c.rebuild(enteringEdit: editing && !c.lastEditing)
        }
        c.applyHighlight(nowRef)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranscriptView
        var textView: TranscriptTextView!
        var scrollView: NSScrollView!
        var lastRev = -1
        var lastEditing = false
        var lastThemeDark: Bool?
        var lastNow: WordRef?
        var wordRanges: [WordRef: NSRange] = [:]
        var updating = false

        init(_ parent: TranscriptView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !updating, parent.editing, let tv = textView else { return }
            parent.onTextChange(tv.string)
        }

        private func baseAttributes(_ th: Theme) -> [NSAttributedString.Key: Any] {
            let p = NSMutableParagraphStyle()
            p.lineSpacing = 8
            p.paragraphSpacing = 15
            p.lineBreakMode = .byWordWrapping
            let font = NSFont(name: "Manrope-Regular", size: 19.5) ?? NSFont.systemFont(ofSize: 19.5)
            return [.font: font, .foregroundColor: NSColor(th.ink), .paragraphStyle: p]
        }

        func rebuild(enteringEdit: Bool) {
            let model = parent.model
            let th = parent.th
            let tv = textView!
            let editing = parent.editing
            let base = baseAttributes(th)
            let out = NSMutableAttributedString()
            var ranges: [WordRef: NSRange] = [:]

            func append(_ s: String, _ attrs: [NSAttributedString.Key: Any]) {
                out.append(NSAttributedString(string: s, attributes: attrs))
            }

            if editing {
                append(model.edited ?? "", base)
            } else if let ed = model.edited {
                append(ed, base)
            } else {
                for (pi, words) in model.paras.enumerated() where !words.isEmpty {
                    if out.length > 0 { append("\n\n", base) }
                    var has = false
                    for (wi, w) in words.enumerated() {
                        if w.isBreak {
                            append(w.text == "\n\n" ? "\n\n" : "\n", base)
                            has = false
                            continue
                        }
                        if w.plain == true {
                            if has { append(" ", base) }
                            append(w.text, base)
                            has = true
                            continue
                        }
                        if has && w.join != true { append(" ", base) }
                        var attrs = base
                        if w.start != nil, model.paraHasAudio(pi) {
                            attrs[.lingolexPara] = NSNumber(value: pi)
                            attrs[.lingolexWord] = NSNumber(value: wi)
                        }
                        let start = out.length
                        append(w.text, attrs)
                        ranges[WordRef(para: pi, word: wi)] = NSRange(location: start, length: out.length - start)
                        has = true
                    }
                }
                // In-progress words: open (steady) + tail (faint) + caret.
                if !model.openW.isEmpty || !model.tail.isEmpty || model.recording {
                    let cur = model.paras.last ?? []
                    let lastWord = cur.last
                    var has = lastWord != nil && !(lastWord!.isBreak)
                    let openAttrs: [NSAttributedString.Key: Any] = {
                        var a = base
                        a[.foregroundColor] = NSColor(th.inkSoft)
                        return a
                    }()
                    let tailAttrs: [NSAttributedString.Key: Any] = {
                        var a = base
                        a[.foregroundColor] = NSColor(th.faint)
                        return a
                    }()
                    func appendPartial(_ words: [Word], _ attrs: [NSAttributedString.Key: Any]) {
                        for w in words {
                            if w.isBreak {
                                append(w.text == "\n\n" ? "\n\n" : "\n", attrs)
                                has = false
                                continue
                            }
                            if has && w.join != true { append(" ", attrs) }
                            append(w.text, attrs)
                            has = true
                        }
                    }
                    appendPartial(model.openW, openAttrs)
                    appendPartial(model.tail, tailAttrs)
                    if model.recording {
                        var caret = base
                        caret[.foregroundColor] = NSColor(th.accent)
                        if model.openW.isEmpty && model.tail.isEmpty && !has { append("", caret) }
                        append("▍", caret)
                    }
                }
            }

            updating = true
            tv.undoManager?.removeAllActions()
            if let storage = tv.textStorage {
                storage.beginEditing()
                storage.setAttributedString(out)
                storage.endEditing()
            }
            tv.isEditable = editing
            tv.isSelectable = true
            tv.typingAttributes = base
            tv.insertionPointColor = NSColor(th.accent)
            tv.selectedTextAttributes = [.backgroundColor: NSColor(th.violet).withAlphaComponent(th.dark ? 0.45 : 0.22)]
            updating = false

            // Re-apply selection attributes that setAttributedString may have cleared.
            if let storage = tv.textStorage, storage.length > 0 { tv.setSelectedRange(NSRange(location: 0, length: 0)) }

            wordRanges = ranges
            lastRev = parent.rev
            lastEditing = editing
            lastThemeDark = th.dark
            lastNow = nil

            let wasFromEdit = !enteringEdit && lastEditing == false
            _ = wasFromEdit
            if enteringEdit {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.editing, let tv = self.textView else { return }
                    tv.window?.makeFirstResponder(tv)
                    tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                }
            } else if !editing {
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.parent.editing, let tv = self.textView, let win = tv.window, win.firstResponder === tv else { return }
                    win.makeFirstResponder(nil)
                }
            }
            if !editing {
                if parent.recording {
                    DispatchQueue.main.async { [weak self] in self?.textView?.scrollToEndOfDocument(nil) }
                } else if enteringEdit == false {
                    DispatchQueue.main.async { [weak self] in self?.textView?.scrollRangeToVisible(NSRange(location: 0, length: 0)) }
                }
            }
        }

        func applyHighlight(_ ref: WordRef?) {
            guard ref != lastNow, let tv = textView, let storage = tv.textStorage else { return }
            let th = parent.th
            if let old = lastNow, let r = wordRanges[old], NSMaxRange(r) <= storage.length {
                storage.removeAttribute(.backgroundColor, range: r)
                storage.addAttribute(.foregroundColor, value: NSColor(th.ink), range: r)
            }
            if let new = ref, let r = wordRanges[new], NSMaxRange(r) <= storage.length {
                storage.addAttribute(.backgroundColor, value: NSColor(th.coral).withAlphaComponent(0.92), range: r)
                storage.addAttribute(.foregroundColor, value: NSColor.white, range: r)
            }
            lastNow = ref
        }
    }
}
