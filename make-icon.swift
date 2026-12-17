// Draws AppIcon.icns. Only needed to change the icon: swift make-icon.swift
import AppKit

let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let size = CGFloat(pixels)
    let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.1, dy: size * 0.1)
    let shape = NSBezierPath(roundedRect: tile, xRadius: size * 0.18, yRadius: size * 0.18)
    NSGradient(starting: NSColor(red: 1, green: 0.27, blue: 0.33, alpha: 1),
               ending: NSColor(red: 1, green: 0.58, blue: 0.25, alpha: 1))!.draw(in: shape, angle: 90)
    let style = NSImage.SymbolConfiguration(pointSize: size * 0.42, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil)!.withSymbolConfiguration(style)!
    pin.draw(in: NSRect(x: (size - pin.size.width) / 2, y: (size - pin.size.height) / 2,
                        width: pin.size.width, height: pin.size.height))
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(points).write(to: set.appending(path: "icon_\(points)x\(points).png"))
    try draw(points * 2).write(to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", set.path, "-o", "AppIcon.icns"])
iconutil.waitUntilExit()
