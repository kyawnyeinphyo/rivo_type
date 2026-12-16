import AVFoundation

/// The microphone, as 16 kHz mono 16-bit samples.
final class Mic {
  private let engine = AVAudioEngine()
  private var running = false

  /// [onSamples] is called on the main queue.
  func start(_ onSamples: @escaping ([Int16]) -> Void) throws {
    let input = engine.inputNode
    let from = input.outputFormat(forBus: 0)
    guard from.sampleRate > 0,
      let to = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: Double(sttSampleRate), channels: 1,
        interleaved: true),
      let converter = AVAudioConverter(from: from, to: to)
    else { throw SpeechError("No microphone was found.") }

    input.installTap(onBus: 0, bufferSize: 4096, format: from) { buffer, _ in
      let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 32
      guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
      var fed = false
      converter.convert(to: out, error: nil) { _, status in
        if fed {
          status.pointee = .noDataNow
          return nil
        }
        fed = true
        status.pointee = .haveData
        return buffer
      }
      guard let data = out.int16ChannelData else { return }
      let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
      DispatchQueue.main.async { onSamples(samples) }
    }
    running = true
    engine.prepare()
    do {
      try engine.start()
    } catch {
      stop()
      throw error
    }
  }

  func stop() {
    if !running { return }
    running = false
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
  }
}
