import AVFoundation
import Foundation

/// What is heard when the person fills a card up by hand: water, fired clay
/// or a press. The Desktop Assistant has no other sound. Computed here when
/// an agent first waits; nothing is recorded.
///
/// All of it, playing too, happens away from the main thread: waking the
/// sound device takes a tenth of a second, and the motion must not wait.
public actor UsageSounds {
    private var made: [AUVLook: Data] = [:]
    /// Kept while they play.
    private var playing: [AVAudioPlayer] = []

    public init() {}

    var preparedForTesting: Set<AUVLook> { Set(made.keys) }

    /// Made ahead, so that a click is answered at once.
    public func prepare(_ look: AUVLook) {
        if made[look] == nil { made[look] = UsageSoundMaker.fill(look: look) }
    }

    public func fill(_ look: AUVLook) {
        prepare(look)
        playing.removeAll { !$0.isPlaying }
        guard playing.count < 4, let data = made[look], let player = try? AVAudioPlayer(data: data) else { return }
        playing.append(player)
        player.play()
    }
}

/// Makes the sound, as 16-bit mono WAV.
enum UsageSoundMaker {
    static let rate = 44_100.0
    static func fill(look: AUVLook) -> Data {
        var track = Track(seconds: look == .wabiSabi ? 3.4 : 2.6)
        switch look {
        case .standard:
            // Drops climbing with the level, then three clear tones as it lands.
            track.hiss(.band, 260, 1_900, q: 0.9, at: 0, attack: 0.5, peak: 0.16, decay: 0.45)
            for i in 0..<8 {
                track.drop(300 * pow(2, Double(i) / 5), 0.2 + Double(i) * 0.02, at: 0.03 + 0.76 * pow(Double(i) / 8, 1.4))
            }
            for (i, tone) in [587.33, 783.99, 1_174.66].enumerated() { track.bell(tone, 0.24, at: 0.80 + Double(i) * 0.07, decay: 1.4) }
        case .wabiSabi:
            track.hiss(.low, 240, 700, q: 0.7, at: 0, attack: 0.7, peak: 0.12, decay: 0.7)
            track.clay(146.83, 0.4, at: 0.95, decay: 2.2)
            track.clay(220, 0.18, at: 1.13, decay: 1.8)
        case .brutalist:
            for i in 0..<8 { track.slam(0.16 + Double(i) * 0.04, at: Double(i) * UsageGaugeMotion.stamp, size: 0.5) }
            track.slam(1, at: 8 * UsageGaugeMotion.stamp, size: 2)
        }
        return track.wav(peak: 0.5)
    }

    /// The same noise each time.
    struct Noise {
        private var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        /// From -1 to 1.
        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 52) - 1
        }
    }

    struct Track {
        enum Filter { case low, band, high }
        private(set) var samples: [Double]
        private var noise = Noise(seed: 7)

        init(seconds: Double) { samples = [Double](repeating: 0, count: Int(seconds * UsageSoundMaker.rate)) }

        private static func envelope(_ t: Double, _ attack: Double, _ peak: Double, _ decay: Double) -> Double {
            if t < attack { return attack > 0.05 ? peak * t / attack : peak * pow(1e-4, 1 - t / attack) }
            return peak * pow(1e-4, (t - attack) / decay)
        }

        private mutating func add(at start: Double, seconds: Double, _ value: (Double) -> Double) {
            let first = Int(start * UsageSoundMaker.rate), count = Int(seconds * UsageSoundMaker.rate)
            for i in 0..<count where first + i < samples.count { samples[first + i] += value(Double(i) / UsageSoundMaker.rate) }
        }

        mutating func tone(_ from: Double, _ to: Double, glide: Double, at: Double, attack: Double, peak: Double, decay: Double) {
            var phase = 0.0
            add(at: at, seconds: attack + decay) { t in
                phase += 2 * .pi * from * pow(to / from, min(1, t / glide)) / UsageSoundMaker.rate
                return sin(phase) * Self.envelope(t, attack, peak, decay)
            }
        }

        mutating func hiss(_ filter: Filter, _ from: Double, _ to: Double, q: Double, at: Double, attack: Double, peak: Double, decay: Double) {
            var low = 0.0, band = 0.0, noise = noise
            add(at: at, seconds: attack + decay) { t in
                let f = 2 * sin(.pi * from * pow(to / from, t / (attack + decay)) / UsageSoundMaker.rate)
                let high = noise.next() - low - band / q
                band += f * high
                low += f * band
                return (filter == .low ? low : filter == .band ? band : high) * Self.envelope(t, attack, peak, decay)
            }
            self.noise = noise
        }

        /// A drop's pitch runs up as its bubble closes.
        mutating func drop(_ pitch: Double, _ level: Double, at: Double) {
            tone(pitch * 0.92, pitch * 1.75, glide: 0.07, at: at, attack: 0.004, peak: level, decay: 0.15)
            tone(pitch * 2.1, pitch * 3, glide: 0.04, at: at, attack: 0.003, peak: level * 0.16, decay: 0.06)
        }

        mutating func bell(_ pitch: Double, _ level: Double, at: Double, decay: Double) {
            for (part, share, length) in [(1.0, 1.0, 1.0), (2.003, 0.32, 0.55), (3.01, 0.1, 0.25)] {
                tone(pitch * part, pitch * part, glide: 1, at: at, attack: 0.004, peak: level * share, decay: decay * length)
            }
        }

        /// A clay bowl, tapped.
        mutating func clay(_ pitch: Double, _ level: Double, at: Double, decay: Double) {
            for (part, share, length) in [(1.0, 1.0, 1.0), (2.32, 0.42, 0.5), (3.86, 0.2, 0.28), (5.9, 0.09, 0.14)] {
                tone(pitch * part, pitch * part * 0.997, glide: 0.2, at: at, attack: 0.003, peak: level * share, decay: decay * length)
            }
            hiss(.low, 1_500, 300, q: 0.7, at: at, attack: 0.002, peak: level * 0.35, decay: 0.04)
        }

        /// A press coming down on steel.
        mutating func slam(_ level: Double, at: Double, size: Double) {
            tone(150, 42, glide: 0.09, at: at, attack: 0.002, peak: level, decay: 0.22 * size)
            tone(290, 120, glide: 0.05, at: at, attack: 0.001, peak: level * 0.4, decay: 0.09 * size)
            hiss(.band, 2_600, 500, q: 0.8, at: at, attack: 0.001, peak: level * 0.6, decay: 0.06 * size)
            guard size > 1 else { return }
            for (i, ring) in [411.0, 633, 1_187, 1_720].enumerated() {
                tone(ring, ring * 0.995, glide: 0.1, at: at, attack: 0.001, peak: level * 0.07 / (Double(i) * 0.5 + 1), decay: 0.5)
            }
        }

        /// A small room.
        private func inRoom() -> [Double] {
            var wet = [Double](repeating: 0, count: samples.count)
            for delay in [1_557, 1_617, 1_491, 1_422] {
                var line = [Double](repeating: 0, count: delay), dull = 0.0
                for i in samples.indices {
                    let out = line[i % delay]
                    dull += (out - dull) * 0.55
                    line[i % delay] = samples[i] + dull * 0.76
                    wet[i] += out * 0.25
                }
            }
            for delay in [225, 556] {
                var line = [Double](repeating: 0, count: delay)
                for i in wet.indices {
                    let held = line[i % delay], input = wet[i] + held * 0.5
                    line[i % delay] = input
                    wet[i] = held - input * 0.5
                }
            }
            return zip(samples, wet).map { $0 + $1 * 0.22 }
        }

        func wav(peak: Double) -> Data {
            var sound = inRoom()
            let loudest = max(1e-9, sound.reduce(0) { max($0, abs($1)) })
            // The last hundredth of a second fades, so that no end clicks.
            let fade = min(441, sound.count)
            for i in 0..<fade { sound[sound.count - 1 - i] *= Double(i) / Double(max(1, fade)) }
            var data = Data(capacity: 44 + sound.count * 2)
            func put<Value: FixedWidthInteger>(_ value: Value) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
            data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + sound.count * 2)); data.append(contentsOf: Array("WAVEfmt ".utf8))
            put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(UsageSoundMaker.rate)); put(UInt32(UsageSoundMaker.rate * 2))
            put(UInt16(2)); put(UInt16(16)); data.append(contentsOf: Array("data".utf8)); put(UInt32(sound.count * 2))
            for sample in sound { put(Int16(max(-1, min(1, sample / loudest * peak)) * 32_767)) }
            return data
        }
    }
}
