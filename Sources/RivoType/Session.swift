// Ported from Rivo Note: lib/service/stt/speech_session.dart.
import Foundation

/// The two models, each on a queue of its own so that the newest words do not
/// wait for the older ones to be tidied. Loading is each queue's first job, so
/// anything asked for meanwhile waits its turn.
final class Engines {
  private let hearing = DispatchQueue(label: "rivo.hearing", qos: .userInitiated)
  private let cleaning = DispatchQueue(label: "rivo.cleaning", qos: .userInitiated)
  private var recogniser: Result<Recogniser, Error>?  // only on hearing
  private var cleaner: Result<Cleaner, Error>?  // only on cleaning

  init(model: String, vocab: String, cleanup: String) {
    hearing.async { self.recogniser = Result { try Recogniser(model: model, vocab: vocab) } }
    cleaning.async { self.cleaner = Result { try Cleaner(path: cleanup) } }
  }

  /// Answers on the main queue once both are loaded, with what went wrong.
  func whenLoaded(_ done: @escaping (Error?) -> Void) {
    hearing.async {
      let heard = self.recogniser
      self.cleaning.async {
        var problem: Error?
        if case .failure(let error)? = heard { problem = error }
        if case .failure(let error)? = self.cleaner { problem = error }
        DispatchQueue.main.async { done(problem) }
      }
    }
  }

  func decode(_ samples: [Int16], done: @escaping (Result<String, Error>) -> Void) {
    hearing.async {
      let result = Result { try self.recogniser!.get().decode(samples) }
      DispatchQueue.main.async { done(result) }
    }
  }

  /// Words that cannot be tidied come back as they were.
  func clean(_ text: String, done: @escaping (String) -> Void) {
    cleaning.async {
      let tidied = (try? self.cleaner!.get())?.clean(text) ?? text
      DispatchQueue.main.async { done(tidied) }
    }
  }

  /// Answers on the main queue after everything asked of one model so far.
  func afterHearing(_ done: @escaping () -> Void) {
    hearing.async { DispatchQueue.main.async(execute: done) }
  }

  func afterCleaning(_ done: @escaping () -> Void) {
    cleaning.async { DispatchQueue.main.async(execute: done) }
  }
}

/// Turns a running stream from the microphone into text. Main queue only.
final class Session {
  /// Tidy once this much is waiting, or once it has been quiet this long.
  private static let cleanAfter = 40
  private static let tidyAfter = 2.0
  private static let partialEvery = 0.6

  private let engines: Engines
  private let onUpdate: (_ committed: String, _ interim: String) -> Void
  private let onError: (Error) -> Void

  private var segmenter = Segmenter()
  private var ticker: Timer?
  private var waiting: [String] = []
  private var inCleanup: [String] = []
  private var partial = ""
  private var segments = 0
  private var quietTicks = 0
  private var fresh = false
  private var decoding = false
  private var stopped = false

  init(
    engines: Engines,
    onUpdate: @escaping (String, String) -> Void,
    onError: @escaping (Error) -> Void
  ) {
    self.engines = engines
    self.onUpdate = onUpdate
    self.onError = onError
    ticker = Timer.scheduledTimer(withTimeInterval: Session.partialEvery, repeats: true) {
      [weak self] _ in self?.tick()
    }
  }

  func add(_ samples: [Int16]) {
    if stopped { return }
    fresh = true
    segmenter.add(samples).forEach(heard)
  }

  /// Works through what was said, so the last words are not lost.
  func finish(_ done: @escaping () -> Void) {
    ticker?.invalidate()
    // Behind any audio already on its way to the main queue.
    DispatchQueue.main.async {
      self.segmenter.flush().forEach(self.heard)
      self.engines.afterHearing {
        self.partial = ""
        if !self.waiting.isEmpty { self.tidy() }
        self.engines.afterCleaning {
          self.show()
          self.stopped = true
          done()
        }
      }
    }
  }

  func stop() {
    stopped = true
    ticker?.invalidate()
  }

  private func tick() {
    quietTicks = segmenter.hasSpeech ? 0 : quietTicks + 1
    if !waiting.isEmpty && Session.partialEvery * Double(quietTicks) >= Session.tidyAfter {
      tidy()
    }
    readPartial()
  }

  private func heard(_ samples: [Int16]) {
    segments += 1
    engines.decode(samples) { result in
      if self.stopped { return }
      switch result {
      case .success(let text):
        self.partial = ""
        if !text.isEmpty { self.waiting.append(text) }
        self.show()
        if self.waiting.joined().utf16.count >= Session.cleanAfter { self.tidy() }
      case .failure(let error):
        self.onError(error)
      }
    }
  }

  private func tidy() {
    let text = waiting.joined()
    waiting = []
    inCleanup.append(text)
    engines.clean(text) { tidied in
      if self.stopped { return }
      self.inCleanup.removeFirst()
      self.show(committed: tidied + " ")
    }
  }

  private func readPartial() {
    // Nothing new to read, or still busy with the last look.
    if decoding || !fresh || !segmenter.hasSpeech { return }

    decoding = true
    fresh = false
    let at = segments
    engines.decode(segmenter.pending) { result in
      self.decoding = false
      // A finished segment may have taken this one's place meanwhile.
      if !self.stopped, at == self.segments, case .success(let text) = result {
        self.partial = text
        self.show()
      }
    }
  }

  private func show(committed: String = "") {
    if stopped { return }
    onUpdate(committed, (inCleanup + waiting + [partial]).joined())
  }
}
