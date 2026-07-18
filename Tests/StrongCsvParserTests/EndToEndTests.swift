import Foundation
import Testing
@testable import StrongCsvParser

/// Runs the parser over the bundled synthetic export — a full-size file
/// mirroring the structure of a real Strong export (see
/// Scripts/generate-fixture.swift). Guards against regressions that only
/// show up at scale or across many sessions.
struct EndToEndTests {

    private func loadFixture() throws -> String {
        let url = try #require(
            Bundle.module.url(forResource: "strong_workouts_sample", withExtension: "csv")
        )
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func parsesFullExport() throws {
        let export = try StrongCSVParser().parse(loadFixture())
        #expect(export.rows.count > 3000)
        #expect(export.weightUnit == nil)  // plain "Weight" header

        let sessions = Set(export.rows.map(\.date))
        #expect(sessions.count > 100)
    }

    @Test func fullExportContainsWarmupsAndDropSets() throws {
        let export = try StrongCSVParser().parse(loadFixture())
        let orders = export.rows.map(\.setOrder)
        #expect(orders.contains(.warmup))
        #expect(orders.contains(.dropSet))
        #expect(orders.contains(.working(1)))
    }

    @Test func fullExportRowsAreWellFormed() throws {
        let export = try StrongCSVParser().parse(loadFixture())
        for row in export.rows {
            #expect(!row.exerciseName.isEmpty)
            #expect(row.reps > 0 || row.weight > 0)
            #expect(row.workoutName != nil)
        }
    }
}
