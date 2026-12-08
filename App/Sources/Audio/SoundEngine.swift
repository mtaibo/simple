import AVFoundation
import Foundation

/// Minimalist procedural synthesizer — produces crisp disintegration ripples and pentatonic chimes
/// with zero bundled audio files. Uses `.ambient` audio session so it respects the mute switch.
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    var isEnabled = true

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var isStarted = false

    private let pentatonicHz: [Double] = [
        523.25, // C5
        587.33, // D5
        659.25, // E5
        783.99, // G5
        880.00, // A5
        1046.50, // C6
        1174.66, // D6
        1318.51, // E6
    ]

    private init() {
        self.format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.55
    }

    /// Crisp tactile dissolve cascade finishing in an ascending pentatonic chime.
    func playDisintegrate(comboIndex: Int, duration: Double) {
        guard isEnabled else { return }
        ensureStarted()
        let idx = max(0, comboIndex - 1) % pentatonicHz.count
        let targetHz = pentatonicHz[idx]
        let buffer = makeDisintegrateBuffer(targetHz: targetHz, duration: max(0.18, min(duration, 0.42)))
        player.scheduleBuffer(buffer, at: nil, options: [])
    }

    func playSwallow(comboIndex: Int) {
        guard isEnabled else { return }
        ensureStarted()
        let idx = max(0, comboIndex - 1) % pentatonicHz.count
        let base = pentatonicHz[idx]
        let buffer = makePopBuffer(freq: base, duration: 0.16, gain: 0.24)
        player.scheduleBuffer(buffer, at: nil, options: [])
    }

    func playError() {
        guard isEnabled else { return }
        ensureStarted()
        let buffer = makePopBuffer(freq: 175.0, duration: 0.22, gain: 0.26)
        player.scheduleBuffer(buffer, at: nil, options: [])
    }

    func playWin() {
        guard isEnabled else { return }
        ensureStarted()
        let notes: [Double] = [523.25, 659.25, 783.99, 1174.66]
        let buffer = makeChordBuffer(frequencies: notes, duration: 0.55, gain: 0.24)
        player.scheduleBuffer(buffer, at: nil, options: [])
    }

    private func ensureStarted() {
        if isStarted && engine.isRunning { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            try engine.start()
            if !player.isPlaying {
                player.play()
            }
            isStarted = true
        } catch {
            isStarted = false
        }
    }

    private func makeDisintegrateBuffer(targetHz: Double, duration: Double) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let totalDuration = duration + 0.16
        let frameCount = AVAudioFrameCount(sampleRate * totalDuration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }

        let grainCount = max(4, Int(duration / 0.042))
        for i in 0 ..< Int(frameCount) {
            let t = Double(i) / sampleRate
            var mix = 0.0

            // Rapid tactile micro-pops as the block dissolves slice by slice.
            for g in 0 ..< grainCount {
                let progress = Double(g) / Double(max(1, grainCount - 1))
                let onset = progress * (duration * 0.72)
                let dt = t - onset
                guard dt >= 0, dt < 0.06 else { continue }
                let freq = targetHz * (0.62 + 0.38 * progress)
                let attack = min(1.0, dt / 0.0025)
                let env = attack * exp(-68.0 * dt)
                mix += (sin(2.0 * .pi * freq * dt) * 0.85 + sin(4.0 * .pi * freq * dt) * 0.15) * env * 0.16
            }

            // Clean resolving pop chime as the block finishes dissolving.
            let popOnset = duration * 0.68
            if t >= popOnset {
                let dt = t - popOnset
                let attack = min(1.0, dt / 0.004)
                let env = attack * exp(-15.5 * dt)
                mix += (sin(2.0 * .pi * targetHz * dt) + 0.22 * sin(4.0 * .pi * targetHz * dt)) * env * 0.26
            }

            channel[i] = Float(max(-0.95, min(0.95, mix)))
        }
        return buffer
    }

    private func makePopBuffer(freq: Double, duration: Double, gain: Float) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }

        for i in 0 ..< Int(frameCount) {
            let t = Double(i) / sampleRate
            let attack = min(1.0, t / 0.004)
            let env = attack * exp(-18.0 * t)
            let sample = sin(2.0 * .pi * freq * t) + 0.18 * sin(4.0 * .pi * freq * t)
            channel[i] = Float(sample * env) * gain
        }
        return buffer
    }

    private func makeChordBuffer(
        frequencies: [Double],
        duration: Double,
        gain: Float
    ) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }

        for i in 0 ..< Int(frameCount) {
            let t = Double(i) / sampleRate
            var mix = 0.0
            for (idx, freq) in frequencies.enumerated() {
                let onset = Double(idx) * 0.055
                guard t >= onset else { continue }
                let localT = t - onset
                let attack = min(1.0, localT / 0.008)
                let env = attack * exp(-6.5 * localT)
                mix += sin(2.0 * .pi * freq * localT) * env
            }
            channel[i] = Float(mix / Double(frequencies.count)) * gain
        }
        return buffer
    }
}
