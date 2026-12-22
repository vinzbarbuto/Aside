// Disegna l'icona dell'app e ne scrive l'iconset. Uso: swift scripts/icon.swift <cartella.iconset>
import AppKit

func hex(_ v: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    func shadow(_ y: CGFloat, _ blur: CGFloat, _ a: CGFloat) {
        let s = NSShadow(); s.shadowOffset = NSSize(width: 0, height: -y * CGFloat(px) / 1024)
        s.shadowBlurRadius = blur * CGFloat(px) / 1024; s.shadowColor = .black.withAlphaComponent(a); s.set()
    }
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    c.saveGState(); shadow(12, 24, 0.28); hex(0xF2B233).setFill(); plate.fill(); c.restoreGState()
    NSGradient(starting: hex(0xFFD36B), ending: hex(0xEE9F1F))!.draw(in: plate, angle: -90)

    // Foglio con l'angolo in basso a destra piegato.
    let r = NSRect(x: 262, y: 262, width: 500, height: 500), k: CGFloat = 62, fold: CGFloat = 132
    let sheet = NSBezierPath()
    sheet.move(to: NSPoint(x: r.minX + k, y: r.minY))
    sheet.line(to: NSPoint(x: r.maxX - fold, y: r.minY))
    sheet.line(to: NSPoint(x: r.maxX, y: r.minY + fold))
    sheet.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.minX, y: r.maxY), radius: k)
    sheet.appendArc(from: NSPoint(x: r.minX, y: r.maxY), to: NSPoint(x: r.minX, y: r.minY), radius: k)
    sheet.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY), radius: k)
    sheet.close()
    c.saveGState(); shadow(14, 40, 0.22); hex(0xFFFDF7).setFill(); sheet.fill(); c.restoreGState()
    let flap = NSBezierPath()
    flap.move(to: NSPoint(x: r.maxX - fold, y: r.minY))
    flap.line(to: NSPoint(x: r.maxX, y: r.minY + fold))
    flap.line(to: NSPoint(x: r.maxX - fold + 34, y: r.minY + fold))
    flap.appendArc(from: NSPoint(x: r.maxX - fold, y: r.minY + fold), to: NSPoint(x: r.maxX - fold, y: r.minY), radius: 34)
    flap.close(); hex(0xF6DDA4).setFill(); flap.fill()

    func line(_ y: CGFloat, _ x0: CGFloat, _ x1: CGFloat, _ color: NSColor) {
        let l = NSBezierPath(); l.lineWidth = 34; l.lineCapStyle = .round
        l.move(to: NSPoint(x: x0, y: y)); l.line(to: NSPoint(x: x1, y: y)); color.setStroke(); l.stroke()
    }
    hex(0xE8961C).setFill(); NSBezierPath(ovalIn: NSRect(x: 322, y: 578, width: 104, height: 104)).fill()
    let t = NSBezierPath(); t.lineWidth = 19; t.lineCapStyle = .round; t.lineJoinStyle = .round
    t.move(to: NSPoint(x: 350, y: 629)); t.line(to: NSPoint(x: 368, y: 610)); t.line(to: NSPoint(x: 399, y: 650)); NSColor.white.setStroke(); t.stroke()
    line(630, 484, 680, hex(0xE4D9C2))
    let ring = NSBezierPath(ovalIn: NSRect(x: 331, y: 427, width: 86, height: 86)); ring.lineWidth = 18; hex(0xE8961C).setStroke(); ring.stroke()
    line(470, 484, 640, hex(0xC9BB9C))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: out.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: out.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
