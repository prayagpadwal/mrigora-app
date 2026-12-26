// Composes the demo video's soundtrack from scratch: an original piece of
// music, plus click and key sounds at the times in the events file. Every
// sound is computed here, so there are no samples or recordings to license.
// Usage: sound <events.json> <music.wav> <effects.wav>   (run by scripts/video.sh)
import Foundation

let rate = 48_000.0, beat = 0.6, bar = 4 * beat
let arguments = CommandLine.arguments
let events = try JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
let total = events["total"]![0], samples = Int(total * rate)

struct Track {
    var left = [Float](repeating: 0, count: samples), right = [Float](repeating: 0, count: samples)

    /// Adds `length` seconds of `sound` (time since the start, in seconds) from `start`.
    mutating func add(at start: Double, length: Double, pan: Double = 0, _ sound: (Double) -> Double) {
        let first = Int(start * rate), l = Float(cos((pan + 1) * .pi / 4)), r = Float(sin((pan + 1) * .pi / 4))
        for i in max(first, 0)..<max(min(first + Int(length * rate), samples), max(first, 0)) {
            let value = Float(sound(Double(i - first) / rate))
            left[i] += value * l; right[i] += value * r
        }
    }
}

struct Noise {
    var state: UInt64 = 0x9E37_79B9_7F4A_7C15
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 2_000_001) / 1_000_000 - 1
    }
}
var noise = Noise()

func pitch(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }
func wave(_ f: Double, _ t: Double) -> Double { sin(2 * .pi * f * t) }

/// A soft bell-like pluck.
func pluck(_ track: inout Track, _ note: Int, at start: Double, level: Double, pan: Double) {
    let f = pitch(note)
    track.add(at: start, length: 1.6, pan: pan) { t in
        let body = wave(f, t) * exp(-3.2 * t) + 0.35 * wave(2 * f, t) * exp(-6 * t) + 0.12 * wave(3.01 * f, t) * exp(-11 * t)
        return level * body * min(t / 0.004, 1) * min((1.6 - t) / 0.1, 1)
    }
}

/// A slow, warm chord note: detuned sines with a few harmonics.
func pad(_ track: inout Track, _ note: Int, at start: Double, length: Double, level: Double, pan: Double) {
    let f = pitch(note), release = 1.2
    track.add(at: start, length: length + release, pan: pan) { t in
        let envelope = min(t / 0.7, 1) * min((length + release - t) / release, 1)
        let tone = wave(f * 0.9985, t) + wave(f * 1.0015, t) + 0.3 * wave(2 * f * 1.001, t) + 0.1 * wave(3 * f, t)
        return level * envelope * tone * (0.9 + 0.1 * wave(0.23, start + t))
    }
}

func bass(_ track: inout Track, _ note: Int, at start: Double, length: Double, level: Double) {
    let f = pitch(note)
    track.add(at: start, length: length) { t in
        level * (wave(f, t) + 0.25 * wave(2 * f, t)) * min(t / 0.01, 1) * min((length - t) / 0.08, 1) * exp(-0.8 * t)
    }
}

func kick(_ track: inout Track, at start: Double, level: Double) {
    track.add(at: start, length: 0.35) { t in
        level * sin(2 * .pi * (48 * t + 3.2 * (1 - exp(-32 * t)))) * exp(-9 * t) * min((0.35 - t) / 0.05, 1)
    }
}

func shaker(_ track: inout Track, at start: Double, level: Double, pan: Double) {
    var last = 0.0
    track.add(at: start, length: 0.09, pan: pan) { t in
        let n = noise.next(); defer { last = n }
        return level * (n - last) * 0.5 * exp(-55 * t) * min(t / 0.004, 1)
    }
}

/// A small room: a few feedback echoes of different lengths, left and right.
func reverb(_ track: Track, amount: Float) -> Track {
    func wash(_ input: [Float], _ delays: [Int]) -> [Float] {
        var output = [Float](repeating: 0, count: input.count)
        for delay in delays {
            var line = [Float](repeating: 0, count: input.count), damped: Float = 0
            for i in input.indices {
                let echo = i >= delay ? line[i - delay] : 0
                damped = 0.6 * echo + 0.4 * damped
                line[i] = input[i] + 0.8 * damped
                output[i] += echo / Float(delays.count)
            }
        }
        return output
    }
    let l = wash(track.left, [1687, 1931, 2203, 2539]), r = wash(track.right, [1741, 1999, 2281, 2417])
    var result = track
    for i in result.left.indices { result.left[i] += amount * l[i]; result.right[i] += amount * r[i] }
    return result
}

// MARK: - Music

/// Four bars each, in D: a chord (from low to high) and its bass note.
let chords: [([Int], Int)] = [([62, 66, 69, 73], 38), ([59, 66, 69, 74], 35), ([62, 67, 71, 74], 43), ([61, 64, 69, 76], 33)]
/// Which chord note each eighth of a bar plays; 4 and up are an octave higher.
let patterns = [[0, 2, 3, 5, 3, 2, 4, 2], [0, 3, 2, 4, 5, 3, 2, 3]]
/// A slow tune over the busier parts: bar in the phrase, beat, note.
let tune: [(Int, Double, Int)] = [(0, 0, 81), (0, 1.5, 78), (0, 3, 76), (1, 0, 74), (1, 2.5, 76),
                                  (2, 0, 78), (2, 1.5, 79), (2, 3, 78), (3, 0, 76), (3, 2, 73)]
var music = Track(), beats = Track()
let bars = Int((total / bar).rounded()), sceneBar = Int((events["changes"]![0] / bar).rounded())
let endBar = Int((events["changes"]!.last! / bar).rounded()), quietBar = Int((events["changes"]!.dropLast().last! / bar).rounded())

for index in 0..<(bars - 1) {
    let start = Double(index) * bar, last = index >= endBar + 1
    let (chord, root) = last ? chords[0] : chords[index % 4]
    let playing = index >= sceneBar && index < endBar, quiet = index >= quietBar
    if last && index > endBar + 1 { continue }
    for (i, note) in chord.enumerated() {
        pad(&music, note, at: start, length: last ? bar * 1.3 : bar - 0.3, level: 0.034, pan: Double(i) * 0.4 - 0.6)
    }
    bass(&beats, root, at: start, length: last ? bar : beat * 2.8, level: playing ? 0.2 : 0.12)
    if playing && !quiet { bass(&beats, root, at: start + beat * 3, length: beat * 0.9, level: 0.15) }

    for (step, degree) in patterns[(index / 2) % 2].enumerated() {
        if !playing && step % 2 == 1 { continue }   // sparse before and after the scenes
        if last && step > 4 { continue }
        let note = chord[degree % 4] + (degree >= 4 ? 12 : 0) + 12
        pluck(&music, note, at: start + Double(step) * beat / 2, level: step == 0 ? 0.085 : 0.06, pan: step % 2 == 0 ? -0.35 : 0.35)
    }
    guard playing, !quiet else { continue }
    for step in 0..<4 { if step % 2 == 0 || index >= sceneBar + 5 { kick(&beats, at: start + Double(step) * beat, level: 0.3) } }
    if index >= sceneBar + 5 {
        for step in 0..<8 { shaker(&beats, at: start + Double(step) * beat / 2, level: step % 2 == 1 ? 0.075 : 0.035, pan: 0.25) }
        for (phraseBar, at, note) in tune where phraseBar == index % 4 {
            pluck(&music, note, at: start + at * beat, level: 0.095, pan: 0.05)
        }
    }
}
pluck(&music, 86, at: Double(endBar + 1) * bar, level: 0.08, pan: 0)

// MARK: - Clicks and keys

var effects = Track()
for time in events["clicks"]! {
    // A trackpad click: a tick going down and a lighter one coming back up.
    for (delay, level, tone) in [(0.0, 0.5, 1900.0), (0.075, 0.24, 2600.0)] {
        effects.add(at: time + delay, length: 0.04) { t in
            level * (0.55 * noise.next() * exp(-420 * t) + 0.6 * wave(tone, t) * exp(-260 * t) + 0.5 * wave(230, t) * exp(-130 * t))
        }
    }
}
for (index, time) in events["keys"]!.enumerated() {
    // Keys differ a little, and a space bar sounds lower.
    let tone = 1300 + 260 * Double((index * 7) % 5), level = 0.15 + 0.03 * Double((index * 3) % 4)
    effects.add(at: time + 0.006 * Double((index * 5) % 3), length: 0.05, pan: Double((index * 3) % 5) * 0.1 - 0.2) { t in
        level * (0.7 * noise.next() * exp(-300 * t) + 0.4 * wave(tone, t) * exp(-240 * t) + 0.6 * wave(170, t) * exp(-95 * t))
    }
}

// MARK: - Writing

func write(_ tracks: [Track], fadeOut: Double, to path: String) throws {
    var body = Data(capacity: samples * 4)
    for i in 0..<samples {
        let left = Float(min(Double(samples - i) / rate / fadeOut, 1))
        for value in [tracks.reduce(0) { $0 + $1.left[i] }, tracks.reduce(0) { $0 + $1.right[i] }] {
            withUnsafeBytes(of: Int16(tanh(value * left) * 32_000).littleEndian) { body.append(contentsOf: $0) }
        }
    }
    func bytes<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    var file = Data("RIFF".utf8) + bytes(UInt32(36 + body.count)) + Data("WAVEfmt ".utf8)
    file += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(2)) + bytes(UInt32(rate))
    file += bytes(UInt32(rate * 4)) + bytes(UInt16(4)) + bytes(UInt16(16)) + Data("data".utf8) + bytes(UInt32(body.count))
    try (file + body).write(to: URL(fileURLWithPath: path))
}
try write([reverb(music, amount: 0.55), beats], fadeOut: 2.5, to: arguments[2])
try write([reverb(effects, amount: 0.08)], fadeOut: 0.1, to: arguments[3])
