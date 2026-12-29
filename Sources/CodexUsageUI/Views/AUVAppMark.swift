import SwiftUI

/// AUV's app icon simplified for text sizes: the bowing attendant raising a
/// ruler. Same shapes as the Windows app's AppMark.svg, on its 16-point grid,
/// drawn in the foreground style so it follows the text beside it.
///
/// A shape, not a canvas: a canvas would wake the graphics chip for it.
struct AUVAppMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        return Self.mark.applying(CGAffineTransform(translationX: rect.midX - 8 * scale, y: rect.midY - 8 * scale).scaledBy(x: scale, y: scale))
    }

    /// All parts as one outline, so that they never darken where they meet.
    private static let mark = parts.reduce(Path()) { mark, part in
        switch part.ink {
        case .fill: mark.union(part.path)
        case let .stroke(width): mark.union(part.path.strokedPath(StrokeStyle(lineWidth: width)))
        }
    }

    private enum Ink {
        case fill
        case stroke(CGFloat)
    }

    private struct Part {
        let path: Path
        let ink: Ink
    }

    private static let parts: [Part] = [
        // The ruler.
        Part(path: Path { path in
            path.move(to: CGPoint(x: 2.6, y: 2.9))
            path.addLine(to: CGPoint(x: 13.8, y: 2.9))
        }, ink: .stroke(1.5)),
        // The bead on top of the hat.
        Part(path: Path(ellipseIn: CGRect(x: 5.4, y: 5.9, width: 1.6, height: 1.6)), ink: .fill),
        // The hat.
        Part(path: Path { path in
            path.move(to: CGPoint(x: 3.5, y: 9.6))
            path.addCurve(to: CGPoint(x: 8.9, y: 9.3),
                          control1: CGPoint(x: 3.9, y: 7.4),
                          control2: CGPoint(x: 8.5, y: 7.4))
            path.closeSubpath()
        }, ink: .fill),
        // The bowed body and the arm that lifts the ruler.
        Part(path: Path { path in
            path.move(to: CGPoint(x: 2.9, y: 14.8))
            path.addCurve(to: CGPoint(x: 7.2, y: 10.5),
                          control1: CGPoint(x: 3.3, y: 12.0),
                          control2: CGPoint(x: 4.7, y: 10.9))
            path.addCurve(to: CGPoint(x: 12.3, y: 4.3),
                          control1: CGPoint(x: 9.6, y: 10.1),
                          control2: CGPoint(x: 11.7, y: 8.9))
        }, ink: .stroke(2.3)),
    ]
}
