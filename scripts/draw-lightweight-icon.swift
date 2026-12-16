// Draws Sable Lightweight's icon master: the tile is itself a page, with a turned-down corner, and the sable's
// sleeping head on it (no tail or nib, so it can't be mistaken for Sable's curl).
// Usage (from the repository root): swift scripts/draw-lightweight-icon.swift
// Writes Assets/sable-lightweight-icon-1024.png. Then build the .icns with:
//   sh scripts/build-icon.sh Assets/sable-lightweight-icon-1024.png Assets/SableLightweight.icns master
// The page keeps the macOS tile shape: since macOS 26, an icon of any other shape is boxed in a gray tile.
// The head is cut from Sable's own simplified mark (Assets/sable-icon-small-mark.png), mirrored and recolored;
// nothing is generated. Coordinates are master points with a top-left origin; the master's tile spans 40 to 984.
import AppKit

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let premultiplied = CGImageAlphaInfo.premultipliedLast.rawValue
func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let paper: UInt32 = 0xF4F0E6
let sage: UInt32 = 0x506257     // the back of the page, shown by the turned corner
let deep: UInt32 = 0x34493D     // the sable
let rule: UInt32 = 0xDDD8CC
let behind: UInt32 = 0xC9D1CB

/// A top-left-origin drawing context.
func canvas(_ width: Int, _ height: Int) -> CGContext {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: premultiplied)!
    context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: 1, y: -1)
    context.setShouldAntialias(true); context.interpolationQuality = .high
    return context
}
/// Draws an image upright into a top-left-origin context.
func place(_ image: CGImage, in rect: CGRect, on context: CGContext) {
    context.saveGState()
    context.translateBy(x: 0, y: rect.minY + rect.maxY); context.scaleBy(x: 1, y: -1)
    context.draw(image, in: rect)
    context.restoreGState()
}
/// A smooth closed (or open) Catmull-Rom curve through the points.
func curve(_ points: [CGPoint], from first: Int = 0, to last: Int? = nil, closed: Bool = true) -> CGPath {
    let n = points.count
    func p(_ i: Int) -> CGPoint { points[(i % n + n) % n] }
    let path = CGMutablePath()
    path.move(to: p(first))
    for i in first..<(last ?? (first + n)) {
        let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
        path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                      control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    if closed { path.closeSubpath() }
    return path
}

// The head, cut from the 640-pixel small mark along a hand-traced outline (mark pixels, top-left origin, unmirrored).
guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: "Assets/sable-icon-small-mark.png") as CFURL, nil),
      let mark = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError("Can't read Assets/sable-icon-small-mark.png") }
let outline = [(330, 70), (480, 80), (500, 140), (484, 196), (497, 250), (505, 295), (503, 335), (490, 368), (462, 382), (430, 384),
               (395, 375), (350, 362), (292, 348), (238, 320), (212, 284), (208, 240), (232, 195), (280, 158), (304, 112)]
    .map { CGPoint(x: $0.0, y: $0.1) }
let cut = canvas(mark.width, mark.height)
cut.addPath(curve(outline)); cut.clip()
place(mark, in: CGRect(x: 0, y: 0, width: mark.width, height: mark.height), on: cut)
// Where the cut runs through the white cheek and chin, close the head with a dark edge.
cut.addPath(curve(outline, from: 3, to: 10, closed: false))
cut.setStrokeColor(CGColor(gray: 0, alpha: 1)); cut.setLineWidth(26); cut.setLineCap(.round); cut.strokePath()
let head = cut.makeImage()!

// Mirror it to face left, recolor (black to deep sage, white to paper), and crop to what shows.
let hw = head.width, hh = head.height
var pixels = [UInt8](repeating: 0, count: hw * hh * 4)
let tint = CGContext(data: &pixels, width: hw, height: hh, bitsPerComponent: 8, bytesPerRow: hw * 4, space: space, bitmapInfo: premultiplied)!
tint.translateBy(x: CGFloat(hw), y: 0); tint.scaleBy(x: -1, y: 1)
tint.draw(head, in: CGRect(x: 0, y: 0, width: hw, height: hh))
var minX = hw, minY = hh, maxX = 0, maxY = 0
let dark = color(paper).components!, light = color(deep).components!   // reversed: a solid sage head, its details in paper
for y in 0..<hh { for x in 0..<hw {
    let i = (y * hw + x) * 4, alpha = Double(pixels[i + 3])
    guard alpha > 0 else { continue }
    if alpha > 128 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
    let lightness = (Double(pixels[i]) + Double(pixels[i + 1]) + Double(pixels[i + 2])) / 3 / alpha
    for c in 0..<3 { pixels[i + c] = UInt8((Double(dark[c]) * (1 - lightness) + Double(light[c]) * lightness) * alpha) }
} }
let sable = tint.makeImage()!.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))!

// A full-bleed sheet of paper: render-icon.swift trims it to the macOS tile shape.
let icon = canvas(side, side)
icon.setFillColor(color(paper)); icon.fill(CGRect(x: 0, y: 0, width: side, height: side))

// Faint ruled lines.
icon.setFillColor(color(rule))
for y in stride(from: 300, to: 900, by: 64) { icon.fill(CGRect(x: 150, y: y, width: 724, height: 3)) }

// The top-right corner, turned down: what's beyond the fold shows pale, and the flap shows the page's sage back.
let fold = 700.0, right = 984.0, top = 40.0, depth = right - fold
func polygon(_ points: [(Double, Double)]) -> CGPath {
    let path = CGMutablePath(); path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }); path.closeSubpath(); return path
}
icon.addPath(polygon([(fold, top - 60), (right + 60, top - 60), (right + 60, top + depth)])); icon.setFillColor(color(behind)); icon.fillPath()
icon.saveGState()
icon.setShadow(offset: CGSize(width: 4, height: 8), blur: 28, color: CGColor(srgbRed: 60 / 255, green: 60 / 255, blue: 50 / 255, alpha: 0.43))
icon.addPath(polygon([(fold, top), (right, top + depth), (fold, top + depth)])); icon.setFillColor(color(sage)); icon.fillPath()
icon.restoreGState()

// The sleeping head, large, a little below and left of center so it clears the turned corner.
let width = 600.0, height = width * Double(sable.height) / Double(sable.width)
place(sable, in: CGRect(x: 490 - width / 2, y: 600 - height / 2, width: width, height: height), on: icon)

try! NSBitmapImageRep(cgImage: icon.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "Assets/sable-lightweight-icon-1024.png"))
print("Wrote Assets/sable-lightweight-icon-1024.png")
