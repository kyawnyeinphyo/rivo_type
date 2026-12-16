import AppKit
import Combine
import SwiftUI

struct ContentView: View {
  @ObservedObject var dictation: Dictation
  private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !dictation.hasModels {
        if let progress = dictation.download {
          ProgressView(value: progress) { Text("Model download \(Int(progress * 100))%") }
        } else {
          Button("Model download လုပ်ရန် (370 MB)") { dictation.fetchModels() }
        }
      }

      if !dictation.trusted {
        Text("တခြား app တွေထဲ စာရိုက်ပေးဖို့ Accessibility permission လိုပါတယ်။")
        Button("Permission ပေးရန်") { Typist.requestTrust() }
      }

      Button(action: dictation.toggle) {
        Label(title, systemImage: dictation.phase == .idle ? "mic" : "stop.circle.fill")
      }
      .controlSize(.large)
      .disabled(!dictation.hasModels || dictation.phase == .finishing)

      Text("ဘယ် app ကမဆို ⌃⌥Space နဲ့ စ / ရပ် လုပ်နိုင်ပါတယ်။")
        .foregroundStyle(.secondary)

      if let problem = dictation.problem {
        Text(problem).foregroundStyle(.red)
      }
      if !dictation.interim.isEmpty {
        Text(dictation.interim).foregroundStyle(.secondary)
      }

      TextEditor(text: $dictation.history).font(.title3)

      HStack {
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(dictation.history, forType: .string)
        }
        Button("ရှင်းရန်") { dictation.history = "" }
      }
      .disabled(dictation.history.isEmpty)
    }
    .padding()
    .frame(minWidth: 420, minHeight: 360)
    .onReceive(tick) { _ in dictation.refreshTrust() }
  }

  private var title: String {
    switch dictation.phase {
    case .idle: return "စပြောရန်"
    case .starting: return "ပြင်ဆင်နေသည်…"
    case .listening: return "နားထောင်နေသည် (ရပ်ရန်)"
    case .finishing: return "စာပြောင်းနေသည်…"
    }
  }
}
