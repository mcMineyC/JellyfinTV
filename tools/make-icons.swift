// Renders the app's main-menu icon and top-shelf banner:  swift tools/make-icons.swift Resources
import AppKit

func render(_ w: Int, _ h: Int, _ path: String, _ draw: (CGContext, CGFloat, CGFloat) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    draw(g.cgContext, CGFloat(w), CGFloat(h))
    g.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let purple = CGColor(red: 0.67, green: 0.36, blue: 0.76, alpha: 1)
let blue = CGColor(red: 0.0, green: 0.64, blue: 0.86, alpha: 1)

func mark(_ c: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
    // A rounded play triangle inside a ring.
    c.setStrokeColor(.white); c.setLineWidth(r * 0.14)
    c.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx - r * 0.3, y: cy + r * 0.48))
    p.addLine(to: CGPoint(x: cx + r * 0.5, y: cy))
    p.addLine(to: CGPoint(x: cx - r * 0.3, y: cy - r * 0.48))
    p.closeSubpath()
    c.setFillColor(.white); c.setLineJoin(.round); c.setLineWidth(r * 0.12)
    c.addPath(p); c.drawPath(using: .fillStroke)
}

func text(_ s: String, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat, centeredIn w: CGFloat? = nil) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .light), .foregroundColor: NSColor.white]
    let str = NSAttributedString(string: s, attributes: attrs)
    let sz = str.size()
    str.draw(at: CGPoint(x: w != nil ? x + (w! - sz.width) / 2 : x, y: y))
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"

render(640, 360, out + "/AppIcon.png") { c, w, h in
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [purple, blue] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    mark(c, w / 2, h / 2 + 34, 82)
    text("Jellyfin", 54, 0, 34, centeredIn: w)
}

render(1280, 360, out + "/TopShelf.png") { c, w, h in
    mark(c, w / 2 - 190, h / 2, 70)
    text("Jellyfin", 110, w / 2 - 90, h / 2 - 68)
}
