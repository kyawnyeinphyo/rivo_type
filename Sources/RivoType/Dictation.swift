import AVFoundation
import AppKit

enum Phase { case idle, starting, listening, finishing }

/// Typing by voice: what is said comes out as text, worked out on this Mac.
/// Nothing is sent anywhere.
@MainActor
final class Dictation: ObservableObject {
  @Published private(set) var phase = Phase.idle { didSet { phaseChanged() } }
  @Published private(set) var interim = ""
  @Published var history = ""
  @Published private(set) var problem: String?
  @Published private(set) var hasModels = ModelStore.hasAll
  @Published private(set) var download: Double?
  @Published private(set) var trusted = Typist.trusted

  var onPhase: ((Phase) -> Void)?

  private let mic = Mic()
  private var engines: Engines?
  private var session: Session?
  private var activity: NSObjectProtocol?

  func refreshTrust() {
    if trusted != Typist.trusted { trusted = Typist.trusted }
  }

  func fetchModels() {
    if download != nil { return }
    download = 0
    problem = nil
    Task {
      do {
        try await ModelStore.download { self.download = $0 }
        hasModels = ModelStore.hasAll
        loadModels()
      } catch {
        problem = error.localizedDescription
      }
      download = nil
    }
  }

  /// Ahead of time, so that the first words are not kept waiting.
  func loadModels() {
    if engines != nil || !hasModels { return }
    engines = Engines(
      model: ModelStore.path(of: modelFile).path,
      vocab: ModelStore.path(of: vocabFile).path,
      cleanup: ModelStore.path(of: cleanupFile).path)
  }

  func toggle() {
    switch phase {
    case .idle: start()
    case .starting, .listening: finish()
    case .finishing: break
    }
  }

  private func start() {
    problem = nil
    loadModels()
    guard engines != nil else {
      problem = "Model တွေ အရင် download လုပ်ပါ။"
      return NSSound.beep()
    }
    phase = .starting
    AVCaptureDevice.requestAccess(for: .audio) { allowed in
      Task { @MainActor in self.listen(allowed) }
    }
  }

  private func listen(_ allowed: Bool) {
    // Stopped while macOS was asking.
    guard phase == .starting, let engines else { return }
    if !allowed { return abandon("Microphone permission မရှိပါ။ System Settings မှာ ဖွင့်ပေးပါ။") }

    let session = Session(
      engines: engines,
      onUpdate: { [weak self] committed, interim in
        MainActor.assumeIsolated { self?.update(committed, interim) }
      },
      onError: { [weak self] error in
        MainActor.assumeIsolated { self?.abandon(error.localizedDescription) }
      })
    self.session = session

    do {
      try mic.start { session.add($0) }
    } catch {
      return abandon(error.localizedDescription)
    }

    engines.whenLoaded { error in
      MainActor.assumeIsolated {
        if self.session !== session { return }
        if let error {
          self.engines = nil
          self.abandon(error.localizedDescription)
        } else if self.phase == .starting {
          self.phase = .listening
        }
      }
    }
  }

  private func finish() {
    guard let session else { return phase = .idle }
    phase = .finishing
    mic.stop()
    session.finish {
      MainActor.assumeIsolated {
        if self.session !== session { return }
        self.session = nil
        self.interim = ""
        self.phase = .idle
      }
    }
  }

  private func abandon(_ message: String) {
    mic.stop()
    session?.stop()
    session = nil
    interim = ""
    problem = message
    phase = .idle
    NSSound.beep()
  }

  private func update(_ committed: String, _ interim: String) {
    if !committed.isEmpty {
      history += committed
      refreshTrust()
      // With this app in front there is no cursor to type at.
      if trusted && !NSApp.isActive { Typist.type(committed) }
    }
    self.interim = interim
  }

  private func phaseChanged() {
    onPhase?(phase)
    // Keeps App Nap from slowing a dictation in the background down.
    if phase == .idle {
      if let activity { ProcessInfo.processInfo.endActivity(activity) }
      activity = nil
    } else if activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Dictation")
    }
  }
}
