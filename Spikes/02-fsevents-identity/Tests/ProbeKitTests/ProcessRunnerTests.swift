import Darwin
import Foundation
import Testing

@testable import ProbeKit

@Suite("Ambiente dei processi figli")
struct ProcessRunnerTests {
  @Test("l'ambiente di un figlio è quello del banco senza la password SMB")
  func childEnvironmentWithholdsPassword() {
    let parent = [
      SMBMount.passwordVariable: "segreto", "PATH": "/usr/bin:/bin", "FSBENCH_DATA_DIR": "/tmp/x",
    ]
    #expect(
      ProcessRunner.childEnvironment(parent)
        == ["PATH": "/usr/bin:/bin", "FSBENCH_DATA_DIR": "/tmp/x"])
  }

  @Test(
    "un comando eseguito con ProcessRunner non vede la password SMB, e vede il resto dell'ambiente corrente"
  )
  func childDoesNotSeePassword() throws {
    let name = SMBMount.passwordVariable
    let visible = "SPIKE02_TEST_CHILD_ENV"
    let previous = getenv(name).map { String(cString: $0) }
    setenv(name, "segreto-di-prova", 1)
    setenv(visible, "visibile", 1)
    defer {
      if let previous { setenv(name, previous, 1) } else { unsetenv(name) }
      unsetenv(visible)
    }
    let output = try ProcessRunner.runChecked("/usr/bin/env", [], timeout: 10)
    #expect(!output.contains(name))
    #expect(!output.contains("segreto-di-prova"))
    #expect(output.contains("\(visible)=visibile"))
  }
}
