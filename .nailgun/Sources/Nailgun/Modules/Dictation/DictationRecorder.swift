import AVFoundation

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
    lock.withLock { samples = [] }
    input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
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

  /// Writes `samples` to `path` as a 16-bit 16 kHz mono WAV.
  static func writeWAV(_ samples: [Float], to path: String) throws {
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]
    let file = try AVAudioFile(
      forWriting: URL(fileURLWithPath: path), settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    guard
      let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
    else {
      return
    }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { source in
      buffer.floatChannelData?[0].update(from: source.baseAddress!, count: samples.count)
    }
    try file.write(from: buffer)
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
    lock.withLock { samples.append(contentsOf: converted) }
  }
}
