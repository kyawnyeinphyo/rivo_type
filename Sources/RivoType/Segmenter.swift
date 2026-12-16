// Ported from Rivo Note: lib/service/stt/segmenter.dart.

/// What the recogniser and the segmenter work in: 16 kHz mono 16-bit.
let sttSampleRate = 16000

private let frameSize = sttSampleRate * 30 / 1000
private let pauseFrames = 13  // 0.4 s of quiet ends a segment
private let minVoiced = 8  // fewer loud frames than this is not speech
private let preRoll = 10
private let maxFrames = 10 * sttSampleRate / frameSize
private let silenceRms: Float = 0.01

/// Cuts a running stream of samples into stretches of speech. Quiet stretches
/// are dropped: the recogniser invents words when it is handed silence.
struct Segmenter {
  private var frames: [[Int16]] = []
  private var levels: [Float] = []
  private var carry: [Int16] = []
  private var quietRun = 0

  /// The stretch still being spoken.
  var pending: [Int16] { Array(frames.joined()) }

  var hasSpeech: Bool { levels.filter { $0 > silenceRms }.count >= minVoiced }

  /// Returns the stretches these samples finished.
  mutating func add(_ samples: [Int16]) -> [[Int16]] {
    carry += samples
    var done: [[Int16]] = []
    var at = 0
    while at + frameSize <= carry.count {
      addFrame(Array(carry[at..<at + frameSize]), into: &done)
      at += frameSize
    }
    carry.removeFirst(at)
    return done
  }

  /// Hands over whatever is left, at the end of the recording.
  mutating func flush() -> [[Int16]] {
    var done: [[Int16]] = []
    emit(frames.count, into: &done)
    carry = []
    return done
  }

  private mutating func addFrame(_ frame: [Int16], into done: inout [[Int16]]) {
    var energy: Float = 0
    for s in frame { energy += Float(s) * Float(s) }
    let level = (energy / Float(frame.count)).squareRoot() / 32768
    frames.append(frame)
    levels.append(level)
    quietRun = level > silenceRms ? 0 : quietRun + 1

    if !levels.contains(where: { $0 > silenceRms }) {
      if frames.count > preRoll {
        frames.removeFirst()
        levels.removeFirst()
      }
    } else if quietRun >= pauseFrames {
      emit(frames.count, into: &done)
    } else if frames.count >= maxFrames {
      // No pause came: cut at the quietest moment of the last three seconds.
      var cut = frames.count - 1
      for i in (frames.count - 100)..<frames.count where levels[i] < levels[cut] {
        cut = i
      }
      emit(cut + 1, into: &done)
    }
  }

  private mutating func emit(_ count: Int, into done: inout [[Int16]]) {
    if levels.prefix(count).filter({ $0 > silenceRms }).count >= minVoiced {
      done.append(Array(frames.prefix(count).joined()))
    }
    frames.removeFirst(count)
    levels.removeFirst(count)
    if frames.isEmpty { quietRun = 0 }
  }
}
