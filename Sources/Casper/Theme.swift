import AppKit
import SwiftUI

/// Black surfaces, blue accents, in both light and dark mode.
enum Theme {
    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    static let black = hex(0x05070B)       // window and pill
    static let card = hex(0x0E131C)        // raised panels
    static let well = hex(0x060A12)        // text areas
    static let line = hex(0x24324A)
    static let text = hex(0xEAF1FF)
    static let soft = hex(0x93A4C0)
    static let blue = hex(0x2563EB)        // fills, white text passes on it
    static let glow = hex(0x6EA8FF)        // blue text and marks on black
}

struct GhostShape: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 44
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: r.minX + x * k, y: r.minY + y * k) }
        var g = Path()
        g.move(to: p(6, 40)); g.addLine(to: p(6, 20))
        g.addArc(center: p(22, 20), radius: 16 * k, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        for (x, y) in [(38, 40), (32.7, 36), (27.3, 40), (22, 36), (16.6, 40), (11.3, 36)] as [(CGFloat, CGFloat)] { g.addLine(to: p(x, y)) }
        g.closeSubpath()
        for x in [16.5, 27.5] as [CGFloat] { g.addEllipse(in: CGRect(x: r.minX + (x - 3) * k, y: r.minY + 17 * k, width: 6 * k, height: 6 * k)) }
        return g
    }
}

struct Ghost: View {
    var color = Theme.glow
    var body: some View { GhostShape().fill(color, style: FillStyle(eoFill: true)) }
}

enum MenuIcon {
    static func image(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.addPath(GhostShape().path(in: r).cgPath)
            c.setFillColor((active ? NSColor(red: 0.23, green: 0.51, blue: 0.96, alpha: 1) : .black).cgColor)
            c.fillPath(using: .evenOdd)
            return true
        }
        img.isTemplate = !active
        return img
    }
}
