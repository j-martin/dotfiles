import AVFoundation
import NailgunKit

/// Records the default input device as 16 kHz mono samples, what Parakeet transcribes and NeMo trains on.
final class DictationRecorder {
  static let sampleRate = 16_000.0

  private let engine = AVAudioEngine()
  private let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: DictationRecorder.sampleRate, channels: 1, interleaved: false)!
  private var converter: AVAudioConverter?
  /// Written by the audio thread, read once stopped.
  private var samples: [Float] = []
  private let lock = NSLock()

  /// Whether it is recording.
  private(set) var isRecording = false
  /// Called once on the main thread when the first audio of a recording arrives: until then, the input device is still
  /// starting, e.g. a Bluetooth microphone, and words said are lost.
  var onFirstAudio: (() -> Void)?
  private var heard = false

  /// Starts recording, throwing when the input device cannot start.
  func start() throws {
    let input = engine.inputNode
    let inputFormat = input.outputFormat(forBus: 0)
    guard let converter = AVAudioConverter(from: inputFormat, to: format) else {
      throw NSError(
        domain: "nailgun.dictation", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Cannot convert the input format \(inputFormat) to 16 kHz mono"])
    }
    self.converter = converter
    lock.withLock {
      samples = []
      heard = false
    }
    // Small buffers, so little of the last word is still in flight when the tap is removed.
    input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
      self?.append(buffer)
    }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      input.removeTap(onBus: 0)
      throw error
    }
    isRecording = true
  }

  /// Returns the samples recorded so far, e.g. for a live preview.
  func snapshot() -> [Float] {
    return lock.withLock { samples }
  }

  /// Drops the samples recorded after the first `count`, e.g. a word dictated by mistake, the recording going on.
  func truncate(to count: Int) {
    lock.withLock {
      if count < samples.count {
        samples.removeLast(samples.count - max(0, count))
      }
    }
  }

  /// Stops recording and returns the samples recorded since `start`.
  func stop() -> [Float] {
    guard isRecording else {
      return []
    }
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    isRecording = false
    converter = nil
    return lock.withLock { samples }
  }

  /// The file extension of `encode`'s format, stored with each clip.
  static let audioFormat = "flac"

  /// Returns `samples` encoded as 16-bit 16 kHz mono FLAC, lossless at about 60% of a WAV.
  static func encode(_ samples: [Float]) throws -> Data {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".flac")
    defer { try? FileManager.default.removeItem(at: url) }
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16,
    ]
    do {
      // Int16 samples, so the encoder takes a 16-bit source: from Float32 it encodes 24 bits, twice the size.
      let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: false)
      guard
        let format = AVAudioFormat(
          commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: false),
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
      else {
        throw NSError(
          domain: "nailgun.dictation", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot buffer the clip"])
      }
      buffer.frameLength = AVAudioFrameCount(samples.count)
      if let channel = buffer.int16ChannelData?[0] {
        for (index, sample) in samples.enumerated() {
          channel[index] = Int16((max(-1, min(1, sample)) * Float(Int16.max)).rounded())
        }
      }
      try file.write(from: buffer)
    }
    return try Data(contentsOf: url)
  }

  /// Returns the samples of the 16 kHz mono audio file at `path`, e.g. a clip of the legacy history.
  static func read(path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    guard
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
    else {
      return []
    }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else {
      return []
    }
    return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
  }

  private func append(_ buffer: AVAudioPCMBuffer) {
    guard let converter else {
      return
    }
    let ratio = format.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
    guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
      return
    }
    var given = false
    var error: NSError?
    converter.convert(to: output, error: &error) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, let channel = output.floatChannelData?[0] else {
      return
    }
    let converted = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    let first = lock.withLock { () -> Bool in
      samples.append(contentsOf: converted)
      defer { heard = true }
      return !heard && !converted.isEmpty
    }
    if first, let onFirstAudio {
      DispatchQueue.main.async(execute: onFirstAudio)
    }
  }
}
