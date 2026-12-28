import Catalog
import DesignSystem
import SwiftUI
struct RootView: View {
  let session: FolderSession
  var body: some View {
    Group {
      if let contents = session.contents {
        VStack(spacing: 0) {
          if contents.images.isEmpty {
            EmptyStateView(title: "Nessuna immagine in questa cartella", systemImage: "photo")
          } else {
            ImageGridView(items: contents.images.map { ImageGridItem(id: $0.url, name: $0.name) })
          }
          Divider()
          Text(contents.summary)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.vertical, 6)
        }
      } else {
        EmptyStateView(title: "Nessuna cartella aperta", systemImage: "folder")
      }
    }
    .frame(minWidth: 640, minHeight: 400)
    .navigationTitle(session.title)
    .dropDestination(for: URL.self) { urls, _ in
      Task { await session.open(urls) }
      return true
    }
    .alert(
      session.notice?.message ?? "",
      isPresented: Binding(
        get: { session.notice != nil }, set: { if !$0 { session.dismissNotice() } })
    ) {
      Button("OK") {}
    }
  }
}
