import AppKit
@testable import CodexUsageUI
import SwiftUI
import Testing

/// With a mouse, macOS shows scroll bars that take room from what they
/// scroll. Something that gets lower by being narrower then fits and does not
/// fit by turns, without end, and the page flickers.
@MainActor
@Suite("Scroll bars that take room", .serialized)
struct AUVThemeScrollTests {
    /// As if a mouse were connected. macOS reads the setting once for a whole
    /// process, so its answer is replaced, and put back.
    private func takingRoom<T>(_ body: () throws -> T) throws -> T {
        let method = try #require(class_getClassMethod(NSScroller.self, #selector(getter: NSScroller.preferredScrollerStyle)))
        let answer: @convention(block) (AnyObject) -> Int = { _ in NSScroller.Style.legacy.rawValue }
        let before = method_setImplementation(method, imp_implementationWithBlock(answer))
        defer { method_setImplementation(method, before) }
        return try body()
    }

    private func scrolls(_ view: NSView) -> [NSScrollView] {
        ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap { scrolls($0) }
    }

    /// How tall what the leftmost one scrolls is, and how much room its bar takes.
    private func tall(_ root: some View, in size: NSSize, hasBar: Bool) throws -> (height: CGFloat, bar: CGFloat) {
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func measure() -> (height: CGFloat, bar: CGFloat)? {
            guard let scroll = scrolls(host).min(by: { $0.convert(NSPoint.zero, to: host).x < $1.convert(NSPoint.zero, to: host).x }), let document = scroll.documentView else { return nil }
            return (document.frame.height, scroll.bounds.width - scroll.contentView.bounds.width)
        }
        func turn(_ count: Int) {
            for _ in 0..<count {
                // Among many other tests the answer alone does not always reach it.
                for scroll in scrolls(host) where scroll.scrollerStyle != .legacy { scroll.scrollerStyle = .legacy }
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
        }
        turn(30)
        // Other tests may keep the machine busy.
        let end = Date().addingTimeInterval(5)
        while Date() < end, measure().map({ ($0.bar > 10) != hasBar }) ?? true { turn(5) }
        turn(5)
        return try #require(measure())
    }

    @Test("The theme editor's test board is as tall with a scroll bar as without, so that it keeps still", arguments: [583.0, 863])
    func boardKeepsStill(width: Double) throws {
        // Themes of its own: the shared ones are other tests' too.
        let editor = AUVThemeBoard(editor: AUVThemeEditor(store: AUVThemeStore()), language: .simplifiedChinese)
        let (low, high) = try takingRoom { (try tall(editor, in: NSSize(width: width, height: 480), hasBar: true), try tall(editor, in: NSSize(width: width, height: 1600), hasBar: false)) }
        #expect(low.bar > 10 && high.bar == 0, "a bar in the low one only: \(low.bar), \(high.bar)")
        #expect(abs(low.height - high.height) < 1, "\(low.height) with a bar, \(high.height) without")
    }
}
