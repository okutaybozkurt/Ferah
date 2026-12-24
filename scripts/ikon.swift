// Uygulama simgesini çizer: swift scripts/ikon.swift App/Assets.xcassets/AppIcon.appiconset
import AppKit

let output = URL(filePath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.displayP3)!

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}

/// Ölçüler 1024'lük tuvale göredir.
func draw(_ size: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: Double(size) / 1024, y: Double(size) / 1024)

    let tile = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil
    )
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * Double(size) / 1024), blur: 24 * Double(size) / 1024, color: color(0, 0, 0, 0.3))
    context.addPath(tile)
    context.setFillColor(color(0.05, 0.5, 0.52))
    context.fillPath()
    context.restoreGState()

    context.addPath(tile)
    context.clip()
    context.drawLinearGradient(
        gradient([color(0.36, 0.86, 0.78), color(0.03, 0.47, 0.55)]),
        start: CGPoint(x: 300, y: 924), end: CGPoint(x: 724, y: 100),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Halka: soluk iz diskin tamamı, dolu yay kullanılan kısım, açıklık ferahlayan yer.
    let center = CGPoint(x: 512, y: 512)
    let radius = 232.0
    context.setLineCap(.round)
    context.setLineWidth(104)
    context.setStrokeColor(color(1, 1, 1, 0.24))
    context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    context.strokePath()

    context.setShadow(offset: CGSize(width: 0, height: -6 * Double(size) / 1024), blur: 18 * Double(size) / 1024, color: color(0, 0.2, 0.25, 0.35))
    context.setStrokeColor(color(1, 1, 1))
    context.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * 0.62, clockwise: true)
    context.strokePath()
    return context.makeImage()!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "ikon-\(points)@\(scale)x.png"
        let bitmap = NSBitmapImageRep(cgImage: draw(points * scale))
        try! bitmap.representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appending(path: "Contents.json"))
