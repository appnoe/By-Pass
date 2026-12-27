import AVFoundation
import UIKit

/// Deep rumble and vibration for explosions.
@MainActor
final class ImpactFeedback {
  var isEnabled = false {
    didSet {
      guard isEnabled, !oldValue else { return }
      let rumble = rumble
      Task(priority: .userInitiated) { await rumble.prepare() }
    }
  }
  /// Follows the sound switch in the dock; the vibration does not.
  var isSoundEnabled = true

  private let rumble = RumbleSound()
  private var lastImpact = Date.distantPast

  /// - Parameter strength: 0 (barely noticeable) to 1 (supernova)
  func impact(strength: CGFloat) {
    guard isEnabled, Date.now.timeIntervalSince(lastImpact) > 0.08 else { return }
    lastImpact = .now
    let style: UIImpactFeedbackGenerator.FeedbackStyle = strength > 0.7 ? .heavy : .medium
    UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: min(max(strength, 0.2), 1))
    guard isSoundEnabled else { return }
    let rumble = rumble
    Task(priority: .userInitiated) { await rumble.play(volume: Float(0.2 + 0.8 * strength)) }
  }
}

/// The rumble itself, synthesised so the app needs no extra audio file.
///
/// An actor because preparing and starting a player activates the audio
/// session, which can block for a while and must stay off the main thread.
actor RumbleSound {
  private var players: [AVAudioPlayer] = []
  private var nextPlayer = 0

  func prepare() {
    guard players.isEmpty else { return }
    let data = RumbleSound.wav()
    players = (0..<3).compactMap { _ in try? AVAudioPlayer(data: data) }
    players.forEach { $0.prepareToPlay() }
  }

  func play(volume: Float) {
    guard !players.isEmpty else { return }
    let player = players[nextPlayer]
    nextPlayer = (nextPlayer + 1) % players.count
    player.currentTime = 0
    player.volume = volume
    player.play()
  }

  /// 1.4 s of a falling sine (130 → 45 Hz) plus low-passed noise, 16-bit mono.
  static func wav(sampleRate: Int = 22_050) -> Data {
    let count = sampleRate * 14 / 10
    var samples = [Int16]()
    samples.reserveCapacity(count)
    var phase = 0.0
    var noise = 0.0
    for index in 0..<count {
      let t = Double(index) / Double(sampleRate)
      phase += 2 * .pi * (45 + 85 * exp(-t * 5)) / Double(sampleRate)
      noise += 0.06 * (Double.random(in: -1...1) - noise)
      let envelope = min(t / 0.005, 1) * exp(-t * 3.2) * min((1.4 - t) / 0.05, 1)
      let value = (0.65 * sin(phase) + 1.4 * noise) * envelope
      samples.append(Int16(max(-1, min(1, value)) * 32_000))
    }

    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let byteCount = UInt32(count * 2)
    data.append(contentsOf: Array("RIFF".utf8)); append(36 + byteCount)
    data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16))
    append(UInt16(1)); append(UInt16(1))
    append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))
    append(UInt16(2)); append(UInt16(16))
    data.append(contentsOf: Array("data".utf8)); append(byteCount)
    samples.forEach { append($0) }
    return data
  }
}
