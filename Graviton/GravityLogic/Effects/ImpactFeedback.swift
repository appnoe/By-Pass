import AVFoundation
import UIKit

/// Deep rumble and vibration for explosions. The sound is synthesised, so the
/// app needs no extra audio file.
@MainActor
final class ImpactFeedback {
  var isEnabled = false {
    didSet {
      if isEnabled, players.isEmpty { preparePlayers() }
    }
  }
  /// Follows the sound switch in the dock; the vibration does not.
  var isSoundEnabled = true

  private var players: [AVAudioPlayer] = []
  private var nextPlayer = 0
  private var lastImpact = Date.distantPast

  /// - Parameter strength: 0 (barely noticeable) to 1 (supernova)
  func impact(strength: CGFloat) {
    guard isEnabled, Date.now.timeIntervalSince(lastImpact) > 0.08 else { return }
    lastImpact = .now
    let style: UIImpactFeedbackGenerator.FeedbackStyle = strength > 0.7 ? .heavy : .medium
    UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: min(max(strength, 0.2), 1))
    guard isSoundEnabled, !players.isEmpty else { return }
    let player = players[nextPlayer]
    nextPlayer = (nextPlayer + 1) % players.count
    player.currentTime = 0
    player.volume = Float(0.2 + 0.8 * strength)
    player.play()
  }

  private func preparePlayers() {
    let data = ImpactFeedback.rumbleWAV()
    players = (0..<3).compactMap { _ in try? AVAudioPlayer(data: data) }
    players.forEach { $0.prepareToPlay() }
  }

  /// 1.4 s of a falling sine (130 → 45 Hz) plus low-passed noise, 16-bit mono.
  static func rumbleWAV(sampleRate: Int = 22_050) -> Data {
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
