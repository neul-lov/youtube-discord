import AppKit
// Draws the app icon, without the YouTube or Discord logo. Argument: the .iconset folder to create
let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = CGFloat(points * scale)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let plate = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.1, dy: side * 0.1)
        NSGradient(starting: NSColor(red: 1, green: 0.42, blue: 0.45, alpha: 1), ending: NSColor(red: 0.45, green: 0.35, blue: 0.95, alpha: 1))!
            .draw(in: NSBezierPath(roundedRect: plate, xRadius: side * 0.18, yRadius: side * 0.18), angle: -60)
        let style = NSImage.SymbolConfiguration(pointSize: side * 0.42, weight: .semibold).applying(.init(paletteColors: [.white]))
        let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)!.withSymbolConfiguration(style)!
        note.draw(in: NSRect(x: (side - note.size.width) / 2, y: (side - note.size.height) / 2, width: note.size.width, height: note.size.height))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
