import AppKit
import CodexUsageUI
import SwiftUI

/// The small window that holds the Fill Up buttons. It hangs on the Desktop
/// Assistant and moves with it, so the assistant keeps its own size and place.
@MainActor
final class DesktopAssistantFillUpPanel {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The first click counts, though AUV is not the active app.
    private final class Host: NSHostingView<DesktopAssistantFillUpView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    static let gap: CGFloat = 0
    let model = DesktopAssistantFillUpModel()
    private let panel: Panel
    private var closing: Task<Void, Never>?

    init(onFill: @escaping ([String]) -> Void) {
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = Host(rootView: DesktopAssistantFillUpView(model: model, onFill: onFill))
    }

    var isVisible: Bool { panel.isVisible }
    var window: NSWindow { panel }

    /// Shows a button for each row that waits, or goes once none does.
    func update(rows: [DesktopAssistantFillUpModel.Row], rowHeight: CGFloat, language: AppLanguage, beside main: NSWindow) {
        let isNeeded = main.isVisible && rows.contains { !$0.agents.isEmpty }
        guard isNeeded else { return close(rows: rows, at: main.isVisible) }
        closing?.cancel()
        closing = nil
        model.language = language
        model.rowHeight = rowHeight
        place(beside: main)
        panel.level = main.level
        if panel.parent !== main { main.addChildWindow(panel, ordered: .above) }
        // Once: at every reading it would come before what the person works in.
        if !panel.isVisible { panel.orderFrontRegardless() }
        if model.rows != rows { model.rows = rows }
    }

    /// To the right, by the figures; to the left where the screen ends.
    func place(beside main: NSWindow) {
        guard let visible = (main.screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = DesktopAssistantFillUpView.width(model.language)
        let (frame, isOnRight) = Self.frame(beside: main.frame, width: width, in: visible)
        if model.isOnRight != isOnRight { model.isOnRight = isOnRight }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    static func frame(beside main: NSRect, width: CGFloat, in visible: NSRect) -> (NSRect, isOnRight: Bool) {
        let margin = DesktopAssistantFillUpView.margin
        let isOnRight = main.maxX + gap + width - margin <= visible.maxX || main.minX - gap - width + margin < visible.minX
        let x = isOnRight ? main.maxX + gap : main.minX - gap - width
        return (NSRect(x: x, y: main.minY - margin, width: width, height: main.height + margin * 2), isOnRight)
    }

    private func close(rows: [DesktopAssistantFillUpModel.Row], at once: Bool) {
        if !model.rows.isEmpty { model.rows = once ? rows : [] }
        guard panel.isVisible, closing == nil else { return }
        guard once else { return orderOut() }
        // The last button leaves in motion first.
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            if !Task.isCancelled { self?.orderOut() }
        }
    }

    func orderOut() {
        closing?.cancel()
        closing = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}
