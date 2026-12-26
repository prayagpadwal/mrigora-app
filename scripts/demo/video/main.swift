// Draws the demo video: title, captioned scenes and end card.
//   video <tour-folder> <icon.png> events            click and key times, as JSON
//   video <tour-folder> <icon.png> <part> <parts>    that share of the frames, raw
// Run by scripts/video.sh.
import AppKit

let fps = 60.0, density = 4.0 / 3, blend = 0.6
let canvas = CGRect(x: 0, y: 0, width: 1920, height: 1080)
/// One bar of the music (100 beats a minute, four to a bar). Scenes change on bars.
let bar = 2.4

struct Scene { let folder: String, bars: Double, title: String, detail: String }
let scenes = [
    Scene(folder: "search", bars: 5, title: "Search the way you talk", detail: "Kinds, dates, sizes and sources, in plain English"),
    Scene(folder: "browse", bars: 4, title: "Every file, sorted by kind", detail: "Select one to see its details and where it came from"),
    Scene(folder: "workspace", bars: 3, title: "One page per project", detail: "Gather files and folders without moving them"),
    Scene(folder: "make-space", bars: 5, title: "Make space", detail: "See what old projects leave behind, and choose what goes to the Trash"),
    Scene(folder: "dark", bars: 3, title: "Light or dark", detail: "It follows your Mac"),
]
let titleLength = 2 * bar, endLength = 3 * bar

let arguments = CommandLine.arguments
let tour = URL(fileURLWithPath: arguments[1], isDirectory: true)
let clips = try scenes.map { try Clip(folder: tour.appendingPathComponent($0.folder), length: $0.bars * bar) }
let starts = scenes.indices.map { i in titleLength + scenes[..<i].reduce(0) { $0 + $1.bars * bar } }
let endStart = titleLength + scenes.reduce(0) { $0 + $1.bars * bar }
let total = endStart + endLength

if arguments[3] == "events" {
    let clicks = zip(clips, starts).flatMap { clip, start in clip.clickTimes.map { $0 + start } }
    let keys = zip(clips, starts).flatMap { clip, start in clip.keyTimes.map { $0 + start } }
    let changes = starts + [endStart]
    let events: [String: [Double]] = ["clicks": clicks, "keys": keys, "changes": changes, "total": [total]]
    print(String(data: try JSONSerialization.data(withJSONObject: events), encoding: .utf8)!)
    exit(0)
}

let icon = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: arguments[2])))!.cgImage!
let windowHeight = 836.0
let windowWidth = windowHeight * clips[0].points.width / clips[0].points.height
let window = CGRect(x: canvas.midX - windowWidth / 2, y: 44, width: windowWidth, height: windowHeight)
let ctx = makeCanvas(width: 1920, height: 1080, density: density)

func text(_ string: String, size: Double, weight: String, y: Double, alpha: Double) {
    guard alpha > 0 else { return }
    let font = NSFont(name: "AvenirNext-\(weight)", size: size) ?? .systemFont(ofSize: size)
    let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: alpha)])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    line.draw(at: CGPoint(x: canvas.midX - line.size().width / 2, y: y))
}

func layer(alpha: Double, _ draw: () -> Void) {
    guard alpha > 0 else { return }
    ctx.saveGState()
    if alpha < 1 { ctx.setAlpha(alpha); ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
    draw()
    if alpha < 1 { ctx.endTransparencyLayer() }
    ctx.restoreGState()
}

let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                     colors: [rgb(0.13, 0.27, 0.47), rgb(0.42, 0.60, 0.80)] as CFArray, locations: [0, 1])!

func drawIcon(centerY: Double, size: Double) {
    // The artwork has its own rounded tile inside a pale margin: show just the tile.
    let tile = CGRect(x: canvas.midX - size / 2, y: centerY - size / 2, width: size, height: size)
    let shape = CGPath(roundedRect: tile, cornerWidth: size * 0.224, cornerHeight: size * 0.224, transform: nil)
    drawWindowFrame(shape, shadowScale: density * 1.4, in: ctx)
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    ctx.draw(icon, in: tile.insetBy(dx: -size * 0.081, dy: -size * 0.081))
    ctx.restoreGState()
}

func drawWindow(_ clip: Clip, at time: Double) {
    let shape = CGPath(roundedRect: window, cornerWidth: 14, cornerHeight: 14, transform: nil)
    drawWindowFrame(shape, shadowScale: density * 1.6, in: ctx)
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    clip.applyCamera(at: time, window: window, bounds: window, in: ctx)
    clip.drawScreen(at: time, frameLength: 1 / fps, window: window, in: ctx)
    clip.drawPointer(at: time, window: window, in: ctx)
    ctx.restoreGState()
}

func drawCaption(_ scene: Scene, since: Double, left: Double) {
    let shown = min(ease((since - 0.15) / 0.55), ease(left / 0.35))
    let rise = (1 - ease((since - 0.15) / 0.55)) * -18
    text(scene.title, size: 58, weight: "DemiBold", y: 966 + rise, alpha: shown)
    text(scene.detail, size: 29, weight: "Medium", y: 912 + rise, alpha: shown * 0.85)
}

func drawFrame(at time: Double) {
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: canvas.maxY), end: CGPoint(x: canvas.maxX, y: 0), options: [])
    let index = starts.lastIndex { $0 <= time + 0.0001 }

    if time < titleLength + blend {
        layer(alpha: 1 - ease((time - titleLength + 0.35) / 0.35)) {
            let arrival = ease(time / 0.9)
            layer(alpha: arrival) { drawIcon(centerY: 690, size: 250 * mix(0.86, 1, arrival)) }
            text("Mrigora", size: 118, weight: "Bold", y: 400, alpha: ease((time - 0.6) / 0.7))
            text("Find any file on your Mac by describing it.", size: 42, weight: "Medium", y: 322, alpha: ease((time - 1.2) / 0.7) * 0.9)
        }
    }
    if let index {
        let since = time - starts[index], length = scenes[index].bars * bar
        let leaving = index == scenes.count - 1 ? 1 - ease((time - endStart) / blend) : 1
        layer(alpha: leaving) {
            if index > 0, since < blend { drawWindow(clips[index - 1], at: clips[index - 1].length - 1 / fps) }
            layer(alpha: ease((since + 1 / fps) / blend)) {
                // The first window rises into place.
                if index == 0 { ctx.translateBy(x: 0, y: (1 - ease(since / 0.8)) * -60) }
                drawWindow(clips[index], at: min(since, length - 1 / fps))
            }
        }
        if time < endStart { drawCaption(scenes[index], since: since, left: length - since) }
    }
    if time >= endStart {
        let t = time - endStart
        layer(alpha: 1 - ease((t - (endLength - 0.7)) / 0.6)) {
            layer(alpha: ease((t - 0.35) / 0.7)) { drawIcon(centerY: 760, size: 200) }
            text("Free and open source", size: 84, weight: "Bold", y: 510, alpha: ease((t - 0.6) / 0.7))
            text("github.com/prayagpadwal/mrigora-app", size: 44, weight: "DemiBold", y: 422, alpha: ease((t - 1.0) / 0.7))
            text("Beta  ·  macOS 14 or later  ·  Apple silicon", size: 30, weight: "Medium", y: 340, alpha: ease((t - 1.4) / 0.7) * 0.85)
            text("Shown with made-up sample files. Music and sounds made for this video.", size: 22, weight: "Medium", y: 70, alpha: ease((t - 1.8) / 0.7) * 0.7)
        }
    }
}

let part = Int(arguments[3])!, parts = Int(arguments[4])!, count = Int((total * fps).rounded())
for frame in (count * part / parts)..<(count * (part + 1) / parts) {
    autoreleasepool {
        ctx.saveGState()
        drawFrame(at: Double(frame) / fps)
        ctx.restoreGState()
        writeFrame(ctx)
    }
}
