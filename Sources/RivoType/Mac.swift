import ApplicationServices
import Carbon.HIToolbox
import Cocoa

/// Typing into whichever app has the cursor. Needs the Accessibility permission.
enum Typist {
  static var trusted: Bool { AXIsProcessTrusted() }

  static func requestTrust() {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
  }

  /// Key events carrying the text itself, so the keyboard layout does not matter
  /// and the clipboard is left alone.
  static func type(_ text: String) {
    let units = Array(text.utf16)
    let source = CGEventSource(stateID: .privateState)
    var start = 0

    // An event holds only about 20 units.
    while start < units.count {
      var end = min(start + 20, units.count)
      // Never between the two halves of one character.
      if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
      var chunk = Array(units[start..<end])

      for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
        // The hotkey's modifiers may still be held.
        event?.flags = []
        event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
        event?.post(tap: .cghidEventTap)
      }
      start = end
    }
  }
}

/// Control-Option-Space, from any app. Carbon's hotkey needs no permission.
final class HotKey {
  private var reference: EventHotKeyRef?
  private let action: () -> Void

  init(_ action: @escaping () -> Void) {
    self.action = action
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, data in
        Unmanaged<HotKey>.fromOpaque(data!).takeUnretainedValue().action()
        return noErr
      },
      1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)

    RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(controlKey | optionKey),
      EventHotKeyID(signature: OSType(0x5256_5459), id: 1),
      GetApplicationEventTarget(), 0, &reference)
  }
}
