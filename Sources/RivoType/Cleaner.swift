import Foundation
import llama

/// saturngod's cleanup model: adds word spaces and punctuation.
final class Cleaner {
  private let model: OpaquePointer
  private let context: OpaquePointer
  private let vocab: OpaquePointer

  private static let contextSize = 2048

  init(path: String) throws {
    llama_backend_init()

    var modelParams = llama_model_default_params()
    modelParams.n_gpu_layers = 0
    guard let model = llama_model_load_from_file(path, modelParams) else {
      throw SpeechError("The cleanup model could not be loaded.")
    }

    var params = llama_context_default_params()
    params.n_ctx = UInt32(Cleaner.contextSize)
    params.n_batch = UInt32(Cleaner.contextSize)
    params.n_threads = 4
    params.n_threads_batch = 4
    guard let context = llama_init_from_model(model, params) else {
      llama_model_free(model)
      throw SpeechError("The cleanup model could not be started.")
    }

    self.model = model
    self.context = context
    vocab = llama_model_get_vocab(model)
  }

  deinit {
    llama_free(context)
    llama_model_free(model)
  }

  func clean(_ text: String) -> String {
    let heard = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let length = text.utf16.count
    let most = Double(length) * 1.3 + 10
    let out = generate(prompt(heard), maxTokens: length * 2 + 40, most: most)
    let words = Cleaner.wordCount(out)

    // A loop or a cut: the words as heard are better than that.
    if Double(words) > most || Double(words) < Double(length) * 0.5 { return text }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Without what this model adds, which does not count as words.
  private static func wordCount(_ text: String) -> Int {
    text.unicodeScalars.filter {
      !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "။" && $0 != "၊"
    }.count
  }

  private func prompt(_ text: String) -> String {
    let gemma = "<start_of_turn>user\n\(text)<end_of_turn>\n<start_of_turn>model\n"
    guard let template = llama_model_chat_template(model, nil) else { return gemma }

    return "user".withCString { role in
      text.withCString { content in
        var message = llama_chat_message(role: role, content: content)
        var buffer = [CChar](repeating: 0, count: text.utf8.count * 2 + 512)
        let n = llama_chat_apply_template(
          template, &message, 1, true, &buffer, Int32(buffer.count))
        guard n > 0, Int(n) < buffer.count else { return gemma }
        return String(decoding: buffer.prefix(Int(n)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
      }
    }
  }

  private func generate(_ prompt: String, maxTokens: Int, most: Double) -> String {
    var tokens = [llama_token](repeating: 0, count: prompt.utf8.count + 16)
    let count = llama_tokenize(
      vocab, prompt, Int32(prompt.utf8.count), &tokens, Int32(tokens.count), true, true)
    guard count > 0, Int(count) + maxTokens < Cleaner.contextSize else { return "" }

    llama_memory_clear(llama_get_memory(context), true)
    let sampler = llama_sampler_init_greedy()
    defer { llama_sampler_free(sampler) }

    var next = Array(tokens.prefix(Int(count)))
    // A character can be split over two tokens, so bytes are gathered.
    var bytes: [UInt8] = []

    for _ in 0..<maxTokens {
      let failed = next.withUnsafeMutableBufferPointer {
        llama_decode(context, llama_batch_get_one($0.baseAddress, Int32($0.count))) != 0
      }
      if failed { break }

      let token = llama_sampler_sample(sampler, context, -1)
      if llama_vocab_is_eog(vocab, token) { break }

      var piece = [CChar](repeating: 0, count: 256)
      let n = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
      if n > 0 { bytes += piece.prefix(Int(n)).map { UInt8(bitPattern: $0) } }

      // Already too long to be kept: the rest is the model going round.
      if Double(Cleaner.wordCount(String(decoding: bytes, as: UTF8.self))) > most { break }
      next = [token]
    }

    return String(decoding: bytes, as: UTF8.self)
  }
}
