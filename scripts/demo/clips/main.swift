// Turns the stills and timeline from `Mrigora --clips` into raw video frames
// on standard output, adding a window frame, pointer, clicks and zoom.
// Usage: clips <clip-folder> <fps>   (run by scripts/clips.sh)
import AppKit

let fps = Double(CommandLine.arguments[2])!, margin = 40.0, loopFade = 0.45
/// Pixels per canvas point: zoomed in, a frame matches the stills' own pixels.
let density = 1.6
let canvas = CGRect(x: 0, y: 0, width: 1200, height: 840)
let clip = try Clip(folder: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
let scale = min((canvas.width - 2 * margin) / clip.points.width, (canvas.height - 2 * margin) / clip.points.height)
let size = CGSize(width: clip.points.width * scale, height: clip.points.height * scale)
let window = CGRect(x: canvas.midX - size.width / 2, y: canvas.midY - size.height / 2, width: size.width, height: size.height)
let shape = CGPath(roundedRect: window, cornerWidth: 12, cornerHeight: 12, transform: nil)
let ctx = makeCanvas(width: 1200, height: 840, density: density)
var opening: CGImage?

for frame in 0..<Int((clip.length * fps).rounded()) {
    let time = Double(frame) / fps
    ctx.saveGState()
    ctx.setFillColor(rgb(0.36, 0.52, 0.72)); ctx.fill(canvas)
    let zoom = clip.applyCamera(at: time, window: window, bounds: canvas, in: ctx)
    drawWindowFrame(shape, shadowScale: density * zoom, in: ctx)
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    clip.drawScreen(at: time, frameLength: 1 / fps, window: window, in: ctx)
    ctx.restoreGState()
    clip.drawPointer(at: time, window: window, in: ctx)
    ctx.restoreGState()
    // End on the first frame, so the loop has no jump.
    if opening == nil { opening = ctx.makeImage() }
    let ending = ease((time + 1 / fps - (clip.length - loopFade)) / loopFade)
    if ending > 0, let opening {
        ctx.setAlpha(ending); ctx.draw(opening, in: canvas); ctx.setAlpha(1)
    }
    writeFrame(ctx)
}
