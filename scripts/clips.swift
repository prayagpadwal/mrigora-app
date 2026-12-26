// Turns the stills and timeline from `Mrigora --clips` into raw video frames
// on standard output, adding a window frame, pointer, clicks and zoom.
// Usage: clips <clip-folder> <fps>   (run by scripts/clips.sh)
import AppKit

struct Beat: Decodable {
    let image: String, hold: Double, pointer: [Double], clicks: Int, zoom: Double, focus: [Double]
}

let fps = Double(CommandLine.arguments[2])!, width = 1200, height = 840, margin = 40.0, fade = 0.25, loopFade = 0.45
/// Pixels per canvas point: zoomed in, a frame matches the stills' own pixels.
let density = 1.6
let pixelWidth = Int(Double(width) * density), pixelHeight = Int(Double(height) * density)
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let beats = try JSONDecoder().decode([Beat].self, from: Data(contentsOf: folder.appendingPathComponent("timeline.json")))
let stills = try beats.map { beat -> CGImage in
    let data = try Data(contentsOf: folder.appendingPathComponent(beat.image))
    return NSBitmapImageRep(data: data)!.cgImage!
}
let points = CGSize(width: Double(stills[0].width) / 2, height: Double(stills[0].height) / 2)
let scale = min((Double(width) - 2 * margin) / points.width, (Double(height) - 2 * margin) / points.height)
let window = CGRect(x: (Double(width) - points.width * scale) / 2, y: (Double(height) - points.height * scale) / 2,
                    width: points.width * scale, height: points.height * scale)

func ease(_ t: Double) -> Double { let t = min(max(t, 0), 1); return t * t * t * (t * (6 * t - 15) + 10) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func gray(_ white: Double, _ alpha: Double = 1) -> CGColor { CGColor(gray: white, alpha: alpha) }
/// A point in the app's window, from its top left, on the canvas.
func canvas(_ p: [Double]) -> CGPoint {
    CGPoint(x: window.minX + p[0] * scale, y: window.maxY - p[1] * scale)
}

func drawPointer(at p: CGPoint, pressed: Bool, in ctx: CGContext) {
    if pressed {
        ctx.setFillColor(CGColor(red: 0.1, green: 0.45, blue: 1, alpha: 0.28))
        ctx.fillEllipse(in: CGRect(x: p.x - 17, y: p.y - 17, width: 34, height: 34))
    }
    let outline: [(Double, Double)] = [(0, 0), (0, -20), (4.6, -15.8), (7.6, -22.6), (10.8, -21.2), (7.9, -14.6), (14, -14.2)]
    ctx.beginPath()
    ctx.addLines(between: outline.map { CGPoint(x: p.x + $0.0, y: p.y + $0.1) })
    ctx.closePath()
    ctx.setFillColor(gray(0)); ctx.setStrokeColor(gray(1)); ctx.setLineWidth(1.6); ctx.setLineJoin(.round)
    ctx.drawPath(using: .fillStroke)
}

let ctx = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: pixelWidth * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.interpolationQuality = .high
ctx.scaleBy(x: density, y: density)
let length = beats.reduce(0) { $0 + $1.hold }
var opening: CGImage?

for (index, beat) in beats.enumerated() {
    let from = index == 0 ? Beat(image: "", hold: 0, pointer: [760, 520], clicks: 0, zoom: beat.zoom, focus: beat.focus)
        : beats[index - 1]
    let start = beats[..<index].reduce(0) { $0 + $1.hold }
    let frames = Int((start * fps).rounded())..<Int(((start + beat.hold) * fps).rounded())
    for frame in frames {
        let t = Double(frame) / fps - start
        let clickStart = beat.hold - 0.22 * Double(beat.clicks)
        // Rest a moment on the new screen, then move, arriving before the click.
        let rest = beat.hold > 1 ? 0.35 : 0
        let travel = max(min(clickStart - rest - 0.1, 0.8), 0.05)
        let moved = ease((t - rest) / travel)
        let zoomed = ease(t / min(0.6, beat.hold))
        let zoom = mix(from.zoom, beat.zoom, zoomed)
        let focus = canvas([mix(from.focus[0], beat.focus[0], zoomed), mix(from.focus[1], beat.focus[1], zoomed)])

        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 0.36, green: 0.52, blue: 0.72, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Zoom around the focus without showing past the canvas's edges.
        let x = min(max(Double(width) / 2 - focus.x * zoom, Double(width) * (1 - zoom)), 0)
        let y = min(max(Double(height) / 2 - focus.y * zoom, Double(height) * (1 - zoom)), 0)
        ctx.translateBy(x: x, y: y); ctx.scaleBy(x: zoom, y: zoom)
        let shape = CGPath(roundedRect: window, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        // Shadows ignore the context's scale.
        let shadow = density * zoom
        ctx.setShadow(offset: CGSize(width: 0, height: -6 * shadow), blur: 18 * shadow, color: gray(0, 0.35))
        ctx.setFillColor(gray(0.92)); ctx.addPath(shape); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(shape); ctx.clip()
        ctx.draw(stills[max(index - 1, 0)], in: window)
        ctx.setAlpha(beat.hold < fade ? 1 : ease((t + 1 / fps) / fade))
        ctx.draw(stills[index], in: window)
        ctx.setAlpha(1)
        for (i, color) in [(1.0, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.78, 0.25)].enumerated() {
            ctx.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: window.minX + 14 + Double(i) * 18, y: window.maxY - 25, width: 11, height: 11))
        }
        ctx.resetClip()
        let to = canvas(beat.pointer), origin = canvas(from.pointer)
        let sinceClick = t - clickStart
        let pressed = beat.clicks > 0 && sinceClick >= 0 && sinceClick.truncatingRemainder(dividingBy: 0.22) < 0.13
        drawPointer(at: CGPoint(x: mix(origin.x, to.x, moved), y: mix(origin.y, to.y, moved)), pressed: pressed, in: ctx)
        ctx.restoreGState()
        // End on the first frame, so the loop has no jump.
        if opening == nil { opening = ctx.makeImage() }
        let ending = ease((start + t + 1 / fps - (length - loopFade)) / loopFade)
        if ending > 0, let opening {
            ctx.setAlpha(ending)
            ctx.draw(opening, in: CGRect(x: 0, y: 0, width: width, height: height))
            ctx.setAlpha(1)
        }
        FileHandle.standardOutput.write(Data(bytes: ctx.data!, count: pixelWidth * pixelHeight * 4))
    }
}
