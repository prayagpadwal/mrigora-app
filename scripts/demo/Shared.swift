// Shared by the demo clips and the demo video: plays the stills and timeline
// that `Mrigora --clips` or `--tour` wrote, with a pointer, clicks and zoom.
import AppKit

struct Beat: Decodable {
    let image: String, pointer: [Double], clicks: Int, zoom: Double, focus: [Double]
    var hold: Double
}

func ease(_ t: Double) -> Double { let t = min(max(t, 0), 1); return t * t * t * (t * (6 * t - 15) + 10) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func gray(_ white: Double, _ alpha: Double = 1) -> CGColor { CGColor(gray: white, alpha: alpha) }
func rgb(_ r: Double, _ g: Double, _ b: Double, _ alpha: Double = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: alpha) }

struct Clip {
    static let fade = 0.25, clickLength = 0.22, typingLimit = 0.2
    let beats: [Beat], stills: [CGImage], starts: [Double], length: Double
    /// The app window's size in points.
    let points: CGSize

    /// `length` stretches or trims the last beat, to end on a bar of music.
    init(folder: URL, length: Double? = nil) throws {
        var beats = try JSONDecoder().decode([Beat].self, from: Data(contentsOf: folder.appendingPathComponent("timeline.json")))
        if let length { beats[beats.count - 1].hold += length - beats.reduce(0) { $0 + $1.hold } }
        stills = try beats.map { beat in
            NSBitmapImageRep(data: try Data(contentsOf: folder.appendingPathComponent(beat.image)))!.cgImage!
        }
        starts = beats.indices.map { i in beats[..<i].reduce(0) { $0 + $1.hold } }
        self.length = beats.reduce(0) { $0 + $1.hold }
        self.beats = beats
        points = CGSize(width: Double(stills[0].width) / 2, height: Double(stills[0].height) / 2)
    }

    var clickTimes: [Double] {
        zip(beats, starts).flatMap { beat, start in
            (0..<beat.clicks).map { start + beat.hold - Self.clickLength * Double(beat.clicks - $0) }
        }
    }
    var keyTimes: [Double] { zip(beats, starts).filter { $0.0.hold < Self.typingLimit }.map(\.1) }

    private func position(at time: Double) -> (index: Int, t: Double, beat: Beat, from: Beat) {
        let index = starts.lastIndex { $0 <= time + 0.0001 } ?? 0
        let beat = beats[index]
        let from = index == 0
            ? Beat(image: "", pointer: [760, 520], clicks: 0, zoom: beat.zoom, focus: beat.focus, hold: 0) : beats[index - 1]
        return (index, max(time - starts[index], 0), beat, from)
    }

    /// Zooms around the current focus without showing past the edges of `bounds`. Returns the zoom.
    @discardableResult
    func applyCamera(at time: Double, window: CGRect, bounds: CGRect, in ctx: CGContext) -> Double {
        let (_, t, beat, from) = position(at: time)
        let zoomed = ease(t / min(0.6, beat.hold))
        let zoom = mix(from.zoom, beat.zoom, zoomed)
        let focus = place([mix(from.focus[0], beat.focus[0], zoomed), mix(from.focus[1], beat.focus[1], zoomed)], in: window)
        let x = min(max(bounds.midX - focus.x * zoom, bounds.maxX - bounds.maxX * zoom), bounds.minX - bounds.minX * zoom)
        let y = min(max(bounds.midY - focus.y * zoom, bounds.maxY - bounds.maxY * zoom), bounds.minY - bounds.minY * zoom)
        ctx.translateBy(x: x, y: y); ctx.scaleBy(x: zoom, y: zoom)
        return zoom
    }

    /// The screen itself, fading from the one before it, plus the window's buttons.
    func drawScreen(at time: Double, frameLength: Double, window: CGRect, in ctx: CGContext) {
        let (index, t, beat, _) = position(at: time)
        ctx.draw(stills[max(index - 1, 0)], in: window)
        ctx.saveGState()
        ctx.setAlpha(beat.hold < Self.fade ? 1 : ease((t + frameLength) / Self.fade))
        ctx.draw(stills[index], in: window)
        ctx.restoreGState()
        let scale = window.width / points.width
        for (i, color) in [rgb(1, 0.37, 0.34), rgb(1, 0.74, 0.18), rgb(0.16, 0.78, 0.25)].enumerated() {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: window.minX + (16 + Double(i) * 20.6) * scale, y: window.maxY - 28.6 * scale, width: 12.6 * scale, height: 12.6 * scale))
        }
    }

    func drawPointer(at time: Double, window: CGRect, in ctx: CGContext) {
        let (_, t, beat, from) = position(at: time)
        let clickStart = beat.hold - Self.clickLength * Double(beat.clicks)
        // Rest a moment on the new screen, then move, arriving before the click.
        let rest = beat.hold > 1 ? 0.35 : 0
        let moved = ease((t - rest) / max(min(clickStart - rest - 0.1, 0.8), 0.05))
        let to = place(beat.pointer, in: window), origin = place(from.pointer, in: window)
        let p = CGPoint(x: mix(origin.x, to.x, moved), y: mix(origin.y, to.y, moved))
        let sinceClick = t - clickStart
        if beat.clicks > 0, sinceClick >= 0, sinceClick.truncatingRemainder(dividingBy: Self.clickLength) < 0.13 {
            ctx.setFillColor(rgb(0.1, 0.45, 1, 0.28))
            ctx.fillEllipse(in: CGRect(x: p.x - 17, y: p.y - 17, width: 34, height: 34))
        }
        let outline: [(Double, Double)] = [(0, 0), (0, -20), (4.6, -15.8), (7.6, -22.6), (10.8, -21.2), (7.9, -14.6), (14, -14.2)]
        ctx.beginPath()
        ctx.addLines(between: outline.map { CGPoint(x: p.x + $0.0, y: p.y + $0.1) })
        ctx.closePath()
        ctx.setFillColor(gray(0)); ctx.setStrokeColor(gray(1)); ctx.setLineWidth(1.6); ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)
    }

    /// A point in the app's window, from its top left, on the canvas.
    private func place(_ p: [Double], in window: CGRect) -> CGPoint {
        let scale = window.width / points.width
        return CGPoint(x: window.minX + p[0] * scale, y: window.maxY - p[1] * scale)
    }
}

/// A bitmap measured in canvas points, `density` pixels to each.
func makeCanvas(width: Int, height: Int, density: Double) -> CGContext {
    let w = Int(Double(width) * density), h = Int(Double(height) * density)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: density, y: density)
    return ctx
}

/// A rounded window with a shadow. Shadows ignore the context's scale, so pass it in.
func drawWindowFrame(_ shape: CGPath, shadowScale: Double, in ctx: CGContext) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6 * shadowScale), blur: 18 * shadowScale, color: gray(0, 0.35))
    ctx.setFillColor(gray(0.92)); ctx.addPath(shape); ctx.fillPath()
    ctx.restoreGState()
}

func writeFrame(_ ctx: CGContext) {
    FileHandle.standardOutput.write(Data(bytes: ctx.data!, count: ctx.bytesPerRow * ctx.height))
}
