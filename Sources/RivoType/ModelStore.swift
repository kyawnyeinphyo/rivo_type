import CryptoKit
import Foundation

struct ModelFile {
  let name: String
  let url: URL
  let bytes: Int
  let sha256: String?
}

private let freococo =
  "https://huggingface.co/thura2/freococo-myanmar-asr-onnx/resolve/e5041e673745d9fcd62872710820c22d8ccb9307"

/// The same files, at the same revisions, as Rivo Note's "burmese" pack.
let modelFile = ModelFile(
  name: "model.onnx", url: URL(string: "\(freococo)/freococo.onnx")!, bytes: 78_115_082,
  sha256: "07f445eb6fd7b558e3d59accd8bdbd579f4af13ef15cd2efb8d271eca0209a3c")
let vocabFile = ModelFile(
  name: "vocab.json", url: URL(string: "\(freococo)/vocab.json")!, bytes: 60_989, sha256: nil)
let cleanupFile = ModelFile(
  name: "cleanup.gguf",
  url: URL(
    string: "https://huggingface.co/saturngod/gemma-3-270m-burmese-fix-GGUF/resolve/"
      + "1565aa0b755ee0726804d866553fc587e8bbca0f/gemma-3-270m-burmese-fix-Q8_0.gguf")!,
  bytes: 291_545_536,
  sha256: "ce47a15d24f5d6ca261211b4b95ab1c66832b20b7b28e60ac4ade5d6971b07ac")

let modelFiles = [modelFile, vocabFile, cleanupFile]

/// A file is moved into place only once it has passed its size and checksum.
enum ModelStore {
  static func path(of file: ModelFile) -> URL {
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("RivoType/models", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent(file.name)
  }

  static func has(_ file: ModelFile) -> Bool {
    let attributes = try? FileManager.default.attributesOfItem(atPath: path(of: file).path)
    return attributes?[.size] as? Int == file.bytes
  }

  static var hasAll: Bool { modelFiles.allSatisfy(has) }

  /// Fetches whatever is missing. [progress] gets 0 to 1 across all of it.
  static func download(progress: @escaping @MainActor (Double) -> Void) async throws {
    let total = Double(modelFiles.reduce(0) { $0 + $1.bytes })
    var before = 0

    for file in modelFiles {
      if !has(file) {
        let done = Double(before)
        try await fetch(file) { fraction in
          Task { @MainActor in progress((done + fraction * Double(file.bytes)) / total) }
        }
      }
      before += file.bytes
      await progress(Double(before) / total)
    }
  }

  private static func fetch(_ file: ModelFile, progress: @escaping (Double) -> Void) async throws {
    let part = path(of: file).appendingPathExtension("part")
    var watching: NSKeyValueObservation?
    defer { watching?.invalidate() }

    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
      let task = URLSession.shared.downloadTask(with: file.url) { temporary, response, error in
        // The temporary file is gone once this returns.
        do {
          if let error { throw error }
          guard let temporary, (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw SpeechError("Could not download \(file.name).")
          }
          try? FileManager.default.removeItem(at: part)
          try FileManager.default.moveItem(at: temporary, to: part)
          done.resume()
        } catch {
          done.resume(throwing: error)
        }
      }
      watching = task.progress.observe(\.fractionCompleted) { value, _ in
        progress(value.fractionCompleted)
      }
      task.resume()
    }

    var hash = SHA256()
    var size = 0
    let handle = try FileHandle(forReadingFrom: part)
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
      hash.update(data: chunk)
      size += chunk.count
    }
    try handle.close()
    let sum = hash.finalize().map { String(format: "%02x", $0) }.joined()

    if size != file.bytes || (file.sha256 != nil && sum != file.sha256) {
      try? FileManager.default.removeItem(at: part)
      throw SpeechError("\(file.name) did not match its checksum.")
    }
    try? FileManager.default.removeItem(at: path(of: file))
    try FileManager.default.moveItem(at: part, to: path(of: file))
  }
}
