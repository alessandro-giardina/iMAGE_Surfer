import Foundation
import Testing

@testable import ProbeKit

@Suite("Meccanismo di aggiornamento e supporto limitato")
struct MechanismRuleTests {
  /// Misure che portano a `notifiche` senza limitazioni.
  static func healthy(p95: Double? = 120) -> MechanismStats {
    MechanismStats(
      volumeClass: "apfs-local", e01: .measured(passed: 5, total: 5),
      e02: .measured(passed: 5, total: 5), e03: .notApplicable,
      e05: .measured(passed: 5, total: 5), enumerationP95Ms: p95)
  }

  @Test("notifiche: E01 ed E02 al 100%, E03 non applicabile, E05 applicabile")
  func notificationsBranch() {
    let decision = MechanismRule.decide(stats: Self.healthy())
    #expect(decision.mechanism == MechanismRule.notifications)
    #expect(!decision.limited)
    #expect(decision.reasons.isEmpty)
    var withE03 = Self.healthy(p95: 5_000)
    withE03.e03 = .measured(passed: 5, total: 5)
    #expect(MechanismRule.decide(stats: withE03).mechanism == MechanismRule.notifications)
  }

  @Test("notifiche+riconciliazione-periodica: E03 sotto il 100% o E05 non applicabile")
  func notificationsAndReconciliationBranch() {
    var stats = Self.healthy()
    stats.e03 = .measured(passed: 0, total: 5)
    let decision = MechanismRule.decide(stats: stats)
    #expect(decision.mechanism == MechanismRule.notificationsAndReconciliation)
    #expect(decision.limited)
    #expect(decision.reasons == ["E03 consegnato 0/5"])

    var e05 = Self.healthy()
    e05.e05 = .measured(passed: 2, total: 5)
    let e05Decision = MechanismRule.decide(stats: e05)
    #expect(e05Decision.mechanism == MechanismRule.notificationsAndReconciliation)
    #expect(e05Decision.reasons == ["E05 applicabile 2/5"])
  }

  @Test("riconciliazione-periodica: E01 o E02 sotto il 100%, enumerazione entro la soglia")
  func periodicReconciliationBranch() {
    var stats = Self.healthy()
    stats.e02 = .measured(passed: 4, total: 5)
    let decision = MechanismRule.decide(stats: stats)
    #expect(decision.mechanism == MechanismRule.periodicReconciliation)
    #expect(decision.reasons == ["E02 consegnato 4/5"])
  }

  @Test("aggiornamento-manuale: ogni altro caso, con la ragione dell'enumerazione")
  func manualBranch() {
    var stats = Self.healthy(p95: 812.34)
    stats.e01 = .measured(passed: 3, total: 5)
    let decision = MechanismRule.decide(stats: stats)
    #expect(decision.mechanism == MechanismRule.manualRefresh)
    #expect(decision.reasons == ["E01 consegnato 3/5", "enumerazione p95 812.3 ms > 600 ms"])

    var missing = Self.healthy(p95: nil)
    missing.e03 = .missing
    let missingDecision = MechanismRule.decide(stats: missing)
    #expect(missingDecision.mechanism == MechanismRule.manualRefresh)
    #expect(missingDecision.reasons == ["E03 non misurato", "enumerazione non misurata"])
  }

  @Test("Il bordo della soglia: 600,0 ms ammesso, 600,1 no")
  func thresholdBoundary() {
    var stats = Self.healthy(p95: 600.0)
    stats.e01 = .measured(passed: 4, total: 5)
    #expect(MechanismRule.decide(stats: stats).mechanism == MechanismRule.periodicReconciliation)
    stats.enumerationP95Ms = 600.1
    #expect(MechanismRule.decide(stats: stats).mechanism == MechanismRule.manualRefresh)
  }

  @Test("Ogni condizione di «limitato» produce la sua ragione")
  func everyLimitedConditionHasItsReason() {
    var rows = Self.healthy()
    rows.rowDrops = [MechanismStats.RowDrop(row: 4, level: MatrixRule.bestEffort)]
    let rowDecision = MechanismRule.decide(stats: rows)
    #expect(rowDecision.mechanism == MechanismRule.notifications)
    #expect(rowDecision.limited)
    #expect(rowDecision.reasons == ["riga 4 scende a best-effort"])

    var transfer = Self.healthy()
    transfer.transferringOps = ["O5-image-metadata"]
    let transferDecision = MechanismRule.decide(stats: transfer)
    #expect(transferDecision.limited)
    #expect(transferDecision.reasons == ["O5-image-metadata trasferisce"])

    var all = Self.healthy()
    all.e03 = .measured(passed: 0, total: 5)
    all.rowDrops = [
      MechanismStats.RowDrop(row: 5, level: MatrixRule.unsupported),
      MechanismStats.RowDrop(row: 4, level: MatrixRule.bestEffort),
    ]
    all.transferringOps = ["O5-image-metadata", "O1-enumerate"]
    #expect(
      MechanismRule.decide(stats: all).reasons == [
        "E03 consegnato 0/5", "riga 4 scende a best-effort", "riga 5 scende a non supportato",
        "O1-enumerate trasferisce", "O5-image-metadata trasferisce",
      ])
  }
}
