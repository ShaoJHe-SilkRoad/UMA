import AppKit
import CodexUsageUI
import SwiftUI

/// Shows the reminder in the corner where macOS puts its own notifications,
/// above other windows and without taking the keyboard, until it is clicked or
/// has been there for fifteen seconds.
@MainActor
final class BreakReminderPanelController {
    private var panel: NSPanel?
    private var closing: Task<Void, Never>?

    func show(worked: TimeInterval, language: AppLanguage) {
        close()
        let content = NSHostingView(rootView: AUVBreakReminderView(worked: worked, language: language) { [weak self] in self?.close() })
        let size = content.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = content
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 16, y: area.maxY - size.height - 16))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(AUVBreakReminderView.staysFor))
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        closing?.cancel()
        panel?.close()
        panel = nil
    }
}
