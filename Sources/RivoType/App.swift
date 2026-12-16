import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let dictation = Dictation()
  private var window: NSWindow!
  private var statusItem: NSStatusItem!
  private var hotKey: HotKey?

  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    buildMainMenu()

    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 440),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
      defer: false)
    window.title = "Rivo Type"
    // Closing only hides it: the app lives on in the menu bar.
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: ContentView(dictation: dictation))
    window.center()

    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    for (title, action) in [
      ("စပြော / ရပ် (⌃⌥Space)", #selector(toggle)),
      ("Window ဖွင့်ရန်", #selector(showWindow)),
      ("ပိတ်ရန်", #selector(quit)),
    ] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      item.target = self
      menu.addItem(item)
    }
    statusItem.menu = menu

    dictation.onPhase = { [weak self] in self?.showIcon($0) }
    showIcon(.idle)
    hotKey = HotKey { [weak self] in
      MainActor.assumeIsolated { self?.toggle() }
    }
    dictation.loadModels()
    showWindow()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { showWindow() }
    return true
  }

  /// Without one, ⌘Q, ⌘C and ⌘V do nothing.
  private func buildMainMenu() {
    let main = NSMenu()
    let app = NSMenu()
    app.addItem(withTitle: "Quit Rivo Type", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

    for submenu in [app, edit] {
      let item = NSMenuItem()
      item.submenu = submenu
      main.addItem(item)
    }
    NSApp.mainMenu = main
  }

  private func showIcon(_ phase: Phase) {
    let symbol: String
    switch phase {
    case .idle: symbol = "mic"
    case .starting: symbol = "hourglass"
    case .listening: symbol = "mic.fill"
    case .finishing: symbol = "ellipsis.circle"
    }
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Rivo Type")
    if phase == .listening {
      let red = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
      red?.isTemplate = false
      statusItem.button?.image = red
    } else {
      statusItem.button?.image = image
    }
  }

  @objc private func toggle() { dictation.toggle() }

  @objc private func showWindow() {
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  @objc private func quit() { NSApp.terminate(nil) }
}
