import AppKit
import SwiftUI

/// Ten notches to drag between. Once touched, the left and right arrow keys
/// move it by one.
struct AUVNotchedSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = "%"
    var titleWidth: CGFloat?
    @ObservedObject var keys: AUVArrowKeys

    /// Whole tens, or twos where there is little to go.
    static func step(_ range: ClosedRange<Double>) -> Double { range.upperBound - range.lowerBound <= 20 ? 2 : 10 }
    /// The last notch may lie a little before the end.
    static func notches(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        let step = step(range)
        return range.lowerBound...(range.lowerBound + ((range.upperBound - range.lowerBound) / step).rounded(.down) * step)
    }
    static func snapped(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        let step = step(range), notches = notches(range)
        return min(notches.upperBound, max(notches.lowerBound, notches.lowerBound + ((value - notches.lowerBound) / step).rounded() * step))
    }

    var body: some View {
        let isHeld = keys.held == title, notches = Self.notches(range)
        HStack(spacing: 10) {
            Text(title).frame(width: titleWidth, alignment: .leading).fixedSize(horizontal: titleWidth == nil, vertical: false)
            Slider(value: Binding(get: { min(notches.upperBound, max(notches.lowerBound, value)) }, set: { value = Self.snapped($0, range) }), in: notches) { began in
                if began { hold() }
            }
            .labelsHidden()
            .accessibilityLabel(title)
            .accessibilityValue("\(Int(value.rounded()))\(unit)")
            Text("\(Int(value.rounded()))\(unit)").monospacedDigit()
                .foregroundStyle(isHeld ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: 42, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded(hold))
        .onDisappear { keys.release(title) }
    }

    private func hold() {
        let value = $value, range = range
        keys.hold(title) { value.wrappedValue = min(range.upperBound, max(range.lowerBound, value.wrappedValue.rounded() + $0)) }
    }
}

/// Which slider the arrow keys move. They are watched for in one window, and
/// left alone while words are typed there.
@MainActor
final class AUVArrowKeys: ObservableObject {
    @Published private(set) var held: String?
    private var move: (Double) -> Void = { _ in }
    private var monitor: Any?
    private weak var window: NSWindow?

    func hold(_ name: String, in window: NSWindow? = NSApp?.keyWindow, _ move: @escaping (Double) -> Void) {
        self.move = move
        if held != name { held = name }
        self.window = window
        // A field that was typed in gives the keys up.
        if window?.firstResponder is NSTextView { window?.makeFirstResponder(nil) }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let key = event
            return MainActor.assumeIsolated { self?.take(key) == true } ? nil : event
        }
    }

    func release(_ name: String) {
        guard held == name else { return }
        held = nil
        move = { _ in }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func take(_ event: NSEvent) -> Bool {
        guard held != nil, event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              window == nil || event.window === window, !(event.window?.firstResponder is NSTextView) else { return false }
        switch event.keyCode {
        case 123: move(-1)
        case 124: move(1)
        default: return false
        }
        return true
    }
}
