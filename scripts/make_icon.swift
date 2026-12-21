import AppKit
let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 100
    NSColor(red: 0.02, green: 0.027, blue: 0.043, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 9*s, y: 9*s, width: 82*s, height: 82*s), xRadius: 19*s, yRadius: 19*s).fill()
    // Ghost from the prototype, on its 44-unit grid, flipped to AppKit's y-up.
    let k = 1.35 * s, ox = 50*s - 22*k, oy = 50*s + 22*k
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: ox + x*k, y: oy - y*k) }
    let g = NSBezierPath()
    g.move(to: p(6, 40)); g.line(to: p(6, 20))
    g.appendArc(withCenter: p(22, 20), radius: 16*k, startAngle: 180, endAngle: 0, clockwise: true)
    for (x, y) in [(38, 40), (32.7, 36), (27.3, 40), (22, 36), (16.6, 40), (11.3, 36)] as [(CGFloat, CGFloat)] { g.line(to: p(x, y)) }
    g.close()
    NSColor(red: 0.23, green: 0.51, blue: 0.96, alpha: 1).setFill(); g.fill()
    NSColor.white.setFill()
    for x in [16.5, 27.5] as [CGFloat] { let c = p(x, 20); NSBezierPath(ovalIn: NSRect(x: c.x-3*k, y: c.y-3*k, width: 6*k, height: 6*k)).fill() }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for b in [16, 32, 128, 256, 512] {
    try png(b).write(to: URL(fileURLWithPath: "\(out)/icon_\(b)x\(b).png"))
    try png(b*2).write(to: URL(fileURLWithPath: "\(out)/icon_\(b)x\(b)@2x.png"))
}
