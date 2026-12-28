import Access
import AppKit
import Catalog
import SwiftUI
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let session = FolderSession(reader: FolderReader())
  func application(_ application: NSApplication, open urls: [URL]) {
    Task {
      await session.open(urls)
    }
  }
}
// Il nome del tipo segue quello del prodotto, che comincia con la minuscola.
// swift-format-ignore: TypeNamesShouldBeCapitalized
@main
// swiftlint:disable:next type_name
struct iMAGESurferApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  var body: some Scene {
    Window("iMAGE Surfer", id: "main") {
      RootView(session: delegate.session)
    }
    .commands {
      FolderCommands(session: delegate.session)
    }
  }
}
