import Darwin
import Foundation

/// I contatori di byte dell'interfaccia di loopback `lo0`: l'oracolo di trasferimento della classe
/// `network-smb`, il cui traffico SMB passa solo dal loopback (AC-5).
///
/// I contatori sono condivisi con gli altri processi della macchina: il rumore si misura con
/// `O0-idle` e si sottrae.
public enum TrafficCounter {
  /// Il nome dell'interfaccia di loopback.
  public static let interface = "lo0"

  /// I byte in ingresso e in uscita di `lo0`: `getifaddrs`, voce `AF_LINK` di `lo0`, campi
  /// `ifi_ibytes` e `ifi_obytes` di `if_data`.
  ///
  /// `if_data` porta contatori a 32 bit, che ricominciano da zero dopo 4 GiB: la differenza fra due
  /// letture si calcola con `delta(from:to:)`, che ne tiene conto.
  ///
  /// - Returns: `(0, 0)` se `lo0` non si trova, cosa che su macOS non accade.
  public static func loopbackBytes() -> (inBytes: UInt64, outBytes: UInt64) {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return (0, 0) }
    defer { freeifaddrs(list) }
    var cursor = list
    while let entry = cursor {
      defer { cursor = entry.pointee.ifa_next }
      guard String(cString: entry.pointee.ifa_name) == interface,
        let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
        let raw = entry.pointee.ifa_data
      else { continue }
      let data = raw.assumingMemoryBound(to: if_data.self).pointee
      return (UInt64(data.ifi_ibytes), UInt64(data.ifi_obytes))
    }
    return (0, 0)
  }

  /// La differenza fra due letture dello stesso contatore a 32 bit, anche se fra le due il
  /// contatore è ripartito da zero. Vale finché fra le due letture passano meno di 4 GiB.
  public static func delta(from before: UInt64, to after: UInt64) -> UInt64 {
    UInt64(UInt32(truncatingIfNeeded: after) &- UInt32(truncatingIfNeeded: before))
  }
}
