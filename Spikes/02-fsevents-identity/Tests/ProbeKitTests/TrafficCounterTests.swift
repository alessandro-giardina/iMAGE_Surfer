import Darwin
import Foundation
import Testing

@testable import ProbeKit

/// Il numero di byte ricevuti dal server, scritto dal suo thread.
private final class ReceivedBytes: @unchecked Sendable {
  private let lock = NSLock()
  private var total = 0

  func add(_ count: Int) {
    lock.lock()
    defer { lock.unlock() }
    total += count
  }

  var value: Int {
    lock.lock()
    defer { lock.unlock() }
    return total
  }
}

@Suite("Contatore di traffico di lo0")
struct TrafficCounterTests {
  static let payload = 4 * 1024 * 1024

  @Test("4 MiB scambiati in TCP su 127.0.0.1 danno un delta di inBytes di lo0 di almeno 4 MiB")
  func loopbackTransferIsCounted() throws {
    let server = socket(AF_INET, SOCK_STREAM, 0)
    try #require(server >= 0)
    defer { close(server) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = 0
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, length) }
    }
    try #require(bound == 0)
    try #require(listen(server, 1) == 0)
    var actual = sockaddr_in()
    var actualLength = length
    _ = withUnsafeMutablePointer(to: &actual) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getsockname(server, $0, &actualLength)
      }
    }

    let before = TrafficCounter.loopbackBytes()
    let received = ReceivedBytes()
    let serverDone = DispatchSemaphore(value: 0)
    let clientDone = DispatchSemaphore(value: 0)
    Thread {
      let connection = accept(server, nil, nil)
      if connection >= 0 {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
          let count = read(connection, &buffer, buffer.count)
          if count <= 0 { break }
          received.add(count)
        }
        close(connection)
      }
      serverDone.signal()
    }.start()
    let port = actual.sin_port
    Thread {
      let client = socket(AF_INET, SOCK_STREAM, 0)
      var target = sockaddr_in()
      target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      target.sin_family = sa_family_t(AF_INET)
      target.sin_port = port
      target.sin_addr.s_addr = inet_addr("127.0.0.1")
      let connected = withUnsafePointer(to: &target) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          connect(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
      if connected == 0 {
        let chunk = [UInt8](repeating: 0xA5, count: 65_536)
        var sent = 0
        while sent < TrafficCounterTests.payload {
          let count = chunk.withUnsafeBytes {
            write(client, $0.baseAddress, min(chunk.count, TrafficCounterTests.payload - sent))
          }
          if count <= 0 { break }
          sent += count
        }
      }
      close(client)
      clientDone.signal()
    }.start()

    #expect(clientDone.wait(timeout: .now() + 60) == .success)
    #expect(serverDone.wait(timeout: .now() + 60) == .success)
    let after = TrafficCounter.loopbackBytes()

    #expect(received.value == Self.payload)
    let delta = TrafficCounter.delta(from: before.inBytes, to: after.inBytes)
    #expect(delta >= UInt64(Self.payload))
  }

  @Test("Il delta tiene conto del contatore a 32 bit ripartito da zero")
  func deltaWrapsAround() {
    #expect(TrafficCounter.delta(from: 100, to: 350) == 250)
    #expect(TrafficCounter.delta(from: UInt64(UInt32.max) - 9, to: 20) == 30)
  }
}
