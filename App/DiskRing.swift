import AppKit

/// Menü çubuğu simgesi: uygulama simgesindeki halkanın canlı hali, disk doldukça dolar.
enum DiskRing {
    static func image(usedFraction: Double, isLow: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            let center = NSPoint(x: bounds.midX, y: bounds.midY)
            let radius = 6.0

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 3
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()

            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: center, radius: radius, startAngle: 90,
                endAngle: 90 - 360 * min(1, max(0, usedFraction)), clockwise: true
            )
            arc.lineWidth = 3
            NSColor.black.setStroke()
            arc.stroke()

            if isLow {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)).fill()
            }
            return true
        }
        // Şablon görüntü: rengi açık ve koyu menü çubuğuna göre macOS seçer.
        image.isTemplate = true
        return image
    }
}
