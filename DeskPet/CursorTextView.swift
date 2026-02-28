//
//  CursorTextView.swift
//  DeskPet
//
//  Created by Esther Li on 2/28/26.
//

import SwiftUI
import AppKit

struct CursorTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    @Binding var height: CGFloat

    var minHeight: CGFloat = 28
    var maxHeight: CGFloat = 120

    /// true 时：程序推进光标（听写）会自动滚到光标
    var followCursor: Bool = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true

        let tv = NSTextView()
        tv.isRichText = false
        tv.importsGraphics = false
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.font = .systemFont(ofSize: 14)
        tv.textColor = .labelColor
        tv.insertionPointColor = .labelColor

        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true

        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: scroll.contentSize.width,
                                                height: .greatestFiniteMagnitude)

        // 文字不要贴边框
        tv.textContainerInset = NSSize(width: 12, height: 10)
        tv.textContainer?.lineFragmentPadding = 4

        tv.delegate = context.coordinator
        tv.string = text
        tv.setSelectedRange(selection)

        scroll.documentView = tv
        context.coordinator.textView = tv

        DispatchQueue.main.async { context.coordinator.recalcHeight() }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let tv = nsView.documentView as? NSTextView else { return }

        // 让 textContainer 宽度跟随 scroll
        if let tc = tv.textContainer {
            tc.containerSize = NSSize(width: nsView.contentSize.width,
                                      height: .greatestFiniteMagnitude)
        }

        // ✅ 关键：如果用户正在输入，且不在听写，不要把旧 state 回写覆盖掉本地编辑
        let isEditingHere = (tv.window?.firstResponder as? NSTextView) == tv
        if isEditingHere && !followCursor {
            // 允许显式清空（例如 Send 后 input=""）
            if text.isEmpty && !tv.string.isEmpty {
                context.coordinator.isProgrammaticText = true
                tv.string = ""
                context.coordinator.isProgrammaticText = false
                tv.setSelectedRange(NSRange(location: 0, length: 0))
            } else {
                // 用户正在编辑时，以 NSTextView 当前值为准，避免首字符被旧 state 覆盖
                if text != tv.string {
                    DispatchQueue.main.async {
                        self.text = tv.string
                        self.selection = tv.selectedRange()
                    }
                }
            }
            context.coordinator.recalcHeight()
            nsView.hasVerticalScroller = height >= maxHeight - 0.5
            return
        }

        // 同步文本（允许听写时程序改动）
        if tv.string != text {
            context.coordinator.isProgrammaticText = true
            tv.string = text
            context.coordinator.isProgrammaticText = false
            if followCursor {
                    context.coordinator.scrollToSelectionThrottled() // ✅ 文本变长也滚
                }
        }

        // 同步 selection（听写推进光标）
        if tv.selectedRange() != selection {
            context.coordinator.isProgrammaticSelection = true
            tv.setSelectedRange(selection)
            context.coordinator.isProgrammaticSelection = false

            if followCursor {
                context.coordinator.scrollToSelectionThrottled()
            }
        }

        context.coordinator.recalcHeight()
        nsView.hasVerticalScroller = height >= maxHeight - 0.5
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CursorTextView
        weak var textView: NSTextView?

        var isProgrammaticText = false
        var isProgrammaticSelection = false

        private var lastScrollAt: TimeInterval = 0

        init(_ parent: CursorTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            guard !isProgrammaticText else { return }

            let newText = tv.string
            let newSel = tv.selectedRange()

            DispatchQueue.main.async {
                self.parent.text = newText
                self.parent.selection = newSel
                self.recalcHeight()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            guard !isProgrammaticSelection else { return }

            let newSel = tv.selectedRange()
            DispatchQueue.main.async { self.parent.selection = newSel }
        }

        func recalcHeight() {
            guard let tv = textView,
                  let lm = tv.layoutManager,
                  let tc = tv.textContainer else { return }

            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc).height
            let inset = tv.textContainerInset.height * 2
            let raw = used + inset

            let clamped = min(max(parent.minHeight, raw), parent.maxHeight)
            if abs(parent.height - clamped) > 0.5 {
                DispatchQueue.main.async { self.parent.height = clamped }
            }
        }

        func scrollToSelectionThrottled() {
            guard let tv = textView else { return }
            let now = Date().timeIntervalSince1970
            if now - lastScrollAt < 0.10 { return } // 100ms
            lastScrollAt = now
            tv.scrollRangeToVisible(tv.selectedRange())
        }
    }
}
