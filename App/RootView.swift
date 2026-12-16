import DesignSystem
import SwiftUI

struct RootView: View {
  var body: some View {
    EmptyStateView(title: "Nessuna cartella aperta", systemImage: "folder")
      .frame(minWidth: 640, minHeight: 400)
  }
}
