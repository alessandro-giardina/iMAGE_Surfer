import SwiftUI

/// Stato vuoto condiviso: un titolo e un simbolo SF, senza azioni.
public struct EmptyStateView: View {
  public let title: String
  public let systemImage: String

  public init(title: String, systemImage: String) {
    self.title = title
    self.systemImage = systemImage
  }

  public var body: some View {
    ContentUnavailableView(title, systemImage: systemImage)
  }
}
