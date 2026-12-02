import Foundation

// Nome del sidecar di un'immagine (AC-3, AC-4).
//
// Il sidecar è `<percorso completo dell'immagine>.xmp`, costruito per concatenazione di stringa e
// **non** con `appendingPathExtension` su una radice: `foto.jpg` ha `foto.jpg.xmp`, `foto.heic`
// ha `foto.heic.xmp`, e le due immagini con la stessa radice hanno sidecar distinti. La forma
// `foto.xmp` serve solo come oracolo negativo.

/// Il nome del sidecar XMP di un'immagine.
public enum SidecarNaming {
  /// Il sidecar di `image`: il suo percorso completo seguito da `.xmp`.
  public static func sidecarURL(for image: URL) -> URL {
    URL(fileURLWithPath: image.fileSystemPath + ".xmp")
  }

  /// La forma `<radice>.xmp` (`foto.xmp` per `foto.jpg`), che il banco non scrive mai: serve solo
  /// come oracolo negativo, per verificare che non esista.
  public static func legacyRootURL(for image: URL) -> URL {
    URL(fileURLWithPath: image.deletingPathExtension().fileSystemPath + ".xmp")
  }
}
