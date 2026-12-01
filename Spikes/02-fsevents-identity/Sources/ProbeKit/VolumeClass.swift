import Foundation

/// Le cinque classi di volume misurate dal cancello n°2. Il valore grezzo è quello scritto in
/// `volumes.json`, nelle righe `PROVA` e `VOLUME` e in `VolumeFacts.volumeClass`.
public enum VolumeClass: String, Codable, Sendable, Equatable, CaseIterable {
  /// Directory sul volume dati interno, `<dati>/local/spike02`.
  case apfsLocal = "apfs-local"
  /// Partizione APFS `SPIKE02APFS` di un disco USB fisico dedicato.
  case externalAPFS = "external-apfs"
  /// Partizione ExFAT dello stesso disco USB (nome in `expectedVolumeName`).
  case externalExFAT = "external-exfat"
  /// Google Drive per desktop, `My Drive/iMAGE-Surfer-Spike02`.
  case syncGDrive = "sync-gdrive"
  /// SMB in loopback, montato su `<dati>/mnt-smb`.
  case networkSMB = "network-smb"

  /// Il titolo della colonna di `RESULT.md`.
  public var columnTitle: String {
    switch self {
    case .apfsLocal: "APFS locale"
    case .externalAPFS: "Esterno APFS"
    case .externalExFAT: "Esterno ExFAT"
    case .syncGDrive: "Cartella sincronizzata"
    case .networkSMB: "Volume di rete"
    }
  }

  /// La classe di destinazione dello spostamento «tra volumi» (scenario A3): `external-apfs` per
  /// tutte le classi, `apfs-local` per `external-apfs` stessa. `sync-gdrive` vive sul volume dati
  /// interno, come `apfs-local`, quindi anche per lei il volume diverso è l'esterno.
  public var crossVolumeTarget: VolumeClass {
    self == .externalAPFS ? .apfsLocal : .externalAPFS
  }

  /// Vero per le due partizioni del disco USB.
  public var isExternal: Bool {
    self == .externalAPFS || self == .externalExFAT
  }

  /// Il nome di volume richiesto dalla guardia delle classi esterne; `nil` per le altre.
  ///
  /// Il nome ExFAT è `SPIKE02EXFA`, di 11 caratteri, e non `SPIKE02EXFAT`: `diskutil` rifiuta un
  /// nome ExFAT di 12 caratteri («does not appear to be a valid volume name for its file
  /// system»), sia in `diskutil image create` sia in `diskutil rename` (sonda del 2026-11-29).
  public var expectedVolumeName: String? {
    switch self {
    case .externalAPFS: "SPIKE02APFS"
    case .externalExFAT: "SPIKE02EXFA"
    case .apfsLocal, .syncGDrive, .networkSMB: nil
    }
  }

  /// Il `statfs.f_fstypename` atteso dalla guardia; `nil` per `sync-gdrive`, la cui guardia
  /// controlla la forma del percorso.
  public var expectedFormat: String? {
    switch self {
    case .apfsLocal, .externalAPFS: "apfs"
    case .externalExFAT: "exfat"
    case .networkSMB: "smbfs"
    case .syncGDrive: nil
    }
  }

  /// Il nome della radice delle prove sotto la cartella o il volume della classe.
  public var rootName: String {
    self == .syncGDrive ? "iMAGE-Surfer-Spike02" : "spike02"
  }
}
