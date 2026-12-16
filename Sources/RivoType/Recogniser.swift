import Foundation
import OnnxRuntimeBindings

struct SpeechError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

/// The freococo CTC recogniser: 16 kHz samples in, Burmese syllables out.
final class Recogniser {
  private let env: ORTEnv
  private let session: ORTSession
  private let tokens: [Int: String]

  init(model: String, vocab: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: vocab))
    guard let words = try JSONSerialization.jsonObject(with: data) as? [String: Int] else {
      throw SpeechError("The vocabulary could not be read.")
    }
    tokens = Dictionary(words.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })

    env = try ORTEnv(loggingLevel: .warning)
    let options = try ORTSessionOptions()
    try options.setIntraOpNumThreads(4)
    session = try ORTSession(env: env, modelPath: model, sessionOptions: options)
  }

  func decode(_ samples: [Int16]) throws -> String {
    // The graph gives nothing for clips under half a second.
    var audio = [Float](repeating: 0, count: max(samples.count, sttSampleRate / 2))
    for (i, s) in samples.enumerated() { audio[i] = Float(s) / 32768 }

    let bytes = audio.withUnsafeBufferPointer {
      NSMutableData(bytes: $0.baseAddress, length: $0.count * MemoryLayout<Float>.size)
    }
    let input = try ORTValue(
      tensorData: bytes, elementType: .float, shape: [1, NSNumber(value: audio.count)])
    let outputs = try session.run(
      withInputs: ["audio": input], outputNames: ["ids"], runOptions: nil)
    guard let output = outputs["ids"] else { throw SpeechError("The model gave no output.") }

    let type = try output.tensorTypeAndShapeInfo().elementType
    let raw = try output.tensorData() as Data
    let ids: [Int] = raw.withUnsafeBytes { buffer in
      type == .int64
        ? buffer.bindMemory(to: Int64.self).map(Int.init)
        : buffer.bindMemory(to: Int32.self).map(Int.init)
    }

    // Greedy CTC: drop repeats, then blanks (id 0).
    var text = ""
    var previous = 0
    for id in ids {
      if id != previous && id != 0 { text += tokens[id] ?? "" }
      previous = id
    }
    return text
  }
}
