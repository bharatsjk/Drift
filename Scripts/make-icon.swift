// Store one PNG per pixel size in a compact ICNS container.
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon <output.icns>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])


let aurora = output.lastPathComponent == "Aurora.icns"
let polar: [UInt32: UInt32] = [
    0x141A46: 0x07182C, 0x3B2F86: 0x144B67, 0xC0628E: 0x13A89E, 0xF4A672: 0xAFFFD4,
    0xFFE2B0: 0x99FFE5, 0xFFB37A: 0x51D3D4, 0xFFE6BF: 0xE0FFF6, 0x6D5BD0: 0x25CDB8,
    0x3E4FB8: 0x157A96, 0x23307F: 0x113D67, 0x121947: 0x07172E
]
func color(_ value: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    let hex = aurora ? polar[value] ?? value : value
    return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func wave(in rect: NSRect, baseline: CGFloat, amplitude: CGFloat, phase: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    let steps = 120
    path.move(to: NSPoint(x: rect.minX, y: rect.minY))
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let x = rect.minX + t * rect.width
        let y = baseline + amplitude * sin(t * .pi * 2.2 + phase + (aurora ? 1.7 : 0))
        path.line(to: NSPoint(x: x, y: y))
    }
    path.line(to: NSPoint(x: rect.maxX, y: rect.minY))
    path.close()
    return path
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let s = CGFloat(pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS icon grid: 824/1024 rounded square, centered, with a soft drop shadow.
    let inset = s * 100 / 1024
    let tile = NSRect(x: inset, y: inset * 1.15, width: s - inset * 2, height: s - inset * 2)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.set()
    color(0x1B1E4B).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    // Dusk sky.
    NSGradient(colors: [color(0x141A46), color(0x3B2F86), color(0xC0628E), color(0xF4A672)],
               atLocations: [0, 0.4, 0.75, 1], colorSpace: .sRGB)!.draw(in: tile, angle: 90)
    // Sun glow.
    let sunCenter = NSPoint(x: tile.midX + tile.width * (aurora ? -0.15 : 0.14), y: tile.minY + tile.height * 0.56)
    let sunRadius = tile.width * 0.17
    NSGradient(colors: [color(0xFFE2B0, 0.9), color(0xFFB37A, 0)])!
        .draw(fromCenter: sunCenter, radius: 0, toCenter: sunCenter, radius: sunRadius * 2.4, options: [])
    color(0xFFE6BF).setFill()
    NSBezierPath(ovalIn: NSRect(x: sunCenter.x - sunRadius, y: sunCenter.y - sunRadius,
                                width: sunRadius * 2, height: sunRadius * 2)).fill()
    // Drifting water layers.
    let layers: [(UInt32, CGFloat, CGFloat, CGFloat)] = [
        (0x6D5BD0, 0.50, 0.045, 0.3),
        (0x3E4FB8, 0.40, 0.050, 1.6),
        (0x23307F, 0.29, 0.045, 2.9),
        (0x121947, 0.18, 0.040, 4.1),
    ]
    for (hex, base, amp, phase) in layers {
        color(hex, 0.92).setFill()
        wave(in: tile, baseline: tile.minY + tile.height * base, amplitude: tile.height * amp, phase: phase).fill()
    }
    // Subtle top sheen.
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.16), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    NSColor.white.withAlphaComponent(0.12).setStroke()
    shape.lineWidth = max(1, s * 0.002)
    shape.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func chunk(_ name: String, _ bytes: Data) -> Data {
    var length = UInt32(bytes.count + 8).bigEndian
    return Data(name.utf8) + withUnsafeBytes(of: &length) { Data($0) } + bytes
}
var images = Data()
for (kind, pixels) in [("icp4",16),("icp5",32),("icp6",64),("ic07",128),("ic08",256),("ic09",512),("ic10",1024)] {
    images.append(chunk(kind, render(pixels: pixels)))
}
let icon = chunk("icns",images)
guard let loaded = NSImage(data: icon), loaded.isValid else { exit(1) }
try icon.write(to: output, options: .atomic)
