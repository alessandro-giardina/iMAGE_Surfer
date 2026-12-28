import AppKit
import Catalog
import SwiftUI
/// Voci del menu File per la cartella aperta.
struct FolderCommands: Commands {
  let session: FolderSession
  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button("Apri cartella…", action: chooseFolder)
        .keyboardShortcut("o")
      Button("Chiudi cartella", action: session.close)
        .keyboardShortcut("w", modifiers: [.command, .shift])
        .disabled(session.contents == nil)
    }
  }
  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Apri"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { await session.open([url]) }
  }
}
