// Renders the example's main-menu icon:  swift make-icon.swift Resources
// (the Makefile runs this for you when Resources/AppIcon.png is missing)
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

let teal = CGColor(red: 0.00, green: 0.55, blue: 0.62, alpha: 1)
let indigo = CGColor(red: 0.25, green: 0.28, blue: 0.80, alpha: 1)

// A ring with a spark in the middle.
func mark(_ c: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
    c.setStrokeColor(.white); c.setLineWidth(r * 0.14)
    c.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    c.setFillColor(.white)
    let d = r * 0.42
    c.fillEllipse(in: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d))
}

func text(_ s: String, _ size: CGFloat, centeredIn w: CGFloat, y: CGFloat) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .light), .foregroundColor: NSColor.white]
    let str = NSAttributedString(string: s, attributes: attrs)
    str.draw(at: CGPoint(x: (w - str.size().width) / 2, y: y))
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"

render(640, 360, out + "/AppIcon.png") { c, w, h in
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [teal, indigo] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    mark(c, w / 2, h / 2 + 34, 82)
    text("Example", 54, centeredIn: w, y: 34)
}
