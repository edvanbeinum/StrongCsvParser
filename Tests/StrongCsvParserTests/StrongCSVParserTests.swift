import Foundation
import Testing
@testable import StrongCsvParser

struct StrongCSVParserTests {

    private static let sampleCSV = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Push",53m,"Overhead Press (Barbell)",1,45.0,10.0,0,0.0,
2025-01-03 08:05:02,"Push",53m,"Overhead Press (Barbell)",2,95.0,8.0,0,0.0,
2025-01-03 08:05:02,"Push",53m,"Iso-Lateral Chest Press (Machine)",1,45.0,10.0,0,0.0,
2025-01-04 09:00:00,"Pull",60m,"Pull Up",1,0.0,8.0,0,0.0,
"""

    @Test func extractsRowsAndPreservesNames() throws {
        let export = try StrongCSVParser().parse(Self.sampleCSV)
        #expect(export.rows.count == 4)
        #expect(export.rows[0].exerciseName == "Overhead Press (Barbell)")
        #expect(export.rows[0].setOrder == .working(1))
        #expect(export.rows[0].weight == 45.0)
        #expect(export.rows[0].reps == 10)
        #expect(export.rows[0].workoutName == "Push")
    }

    @Test func groupsBySessionTimestamp() throws {
        let export = try StrongCSVParser().parse(Self.sampleCSV)
        let sessions = Set(export.rows.map(\.date))
        #expect(sessions.count == 2)
    }

    @Test func skipsZeroRepsAndZeroWeightLines() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Cardio",30m,"Run",1,0.0,0.0,5000,1800.0,
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,135.0,5.0,0,0.0,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows.count == 1)
        #expect(export.rows[0].exerciseName == "Bench Press")
    }

    @Test func keepsEmptySetsWhenAskedTo() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Cardio",30m,"Run",1,0.0,0.0,5000,1800.0,
"""
        let export = try StrongCSVParser(skipsEmptySets: false).parse(csv)
        #expect(export.rows.count == 1)
        #expect(export.rows[0].distance == 5000)
        #expect(export.rows[0].seconds == 1800)
    }

    @Test func acceptsWarmupAndDropSetCodes() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-07 08:07:41,"Legs",49m,"Squat",W,45.0,10.0,0,0.0,
2025-01-07 08:07:41,"Legs",49m,"Squat",1,135.0,8.0,0,0.0,
2025-01-07 08:07:41,"Legs",49m,"Calf Raise",1,100.0,13.0,0,0.0,
2025-01-07 08:07:41,"Legs",49m,"Calf Raise",D,55.0,25.0,0,0.0,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows.count == 4)
        let squat = export.rows.filter { $0.exerciseName == "Squat" }
        #expect(squat.map(\.setOrder).sorted() == [.warmup, .working(1)])
        let calf = export.rows.filter { $0.exerciseName == "Calf Raise" }
        #expect(calf.map(\.setOrder).sorted() == [.working(1), .dropSet])
    }

    @Test func setOrderSortsWarmupBeforeWorkingBeforeDrop() {
        let unsorted: [StrongCSVParser.SetOrder] = [.dropSet, .working(2), .warmup, .working(1)]
        #expect(unsorted.sorted() == [.warmup, .working(1), .working(2), .dropSet])
    }

    // MARK: - Weight unit detection

    @Test func detectsKilogramHeader() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight (kg),Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,60.0,5.0,0,0.0,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.weightUnit == .kilograms)
        #expect(export.rows[0].weight == 60.0)
    }

    @Test func detectsPoundHeader() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight (lbs),Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,135.0,5.0,0,0.0,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.weightUnit == .pounds)
    }

    @Test func plainWeightHeaderYieldsNilUnit() throws {
        let export = try StrongCSVParser().parse(Self.sampleCSV)
        #expect(export.weightUnit == nil)
    }

    // MARK: - Format robustness

    @Test func stripsByteOrderMark() throws {
        let export = try StrongCSVParser().parse("\u{FEFF}" + Self.sampleCSV)
        #expect(export.rows.count == 4)
    }

    @Test func handlesCRLFLineEndings() throws {
        let crlf = Self.sampleCSV.replacingOccurrences(of: "\n", with: "\r\n")
        let export = try StrongCSVParser().parse(crlf)
        #expect(export.rows.count == 4)
    }

    @Test func handlesCommasInsideQuotedFields() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Push, Heavy",53m,"Press, Overhead (Barbell)",1,45.0,10.0,0,0.0,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows[0].exerciseName == "Press, Overhead (Barbell)")
        #expect(export.rows[0].workoutName == "Push, Heavy")
    }

    @Test func handlesEscapedQuotesInsideQuotedFields() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE,Notes
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,135.0,5.0,0,0.0,,"felt ""heavy"" today"
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows[0].notes == #"felt "heavy" today"#)
    }

    @Test func handlesNewlinesInsideQuotedNotes() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE,Notes
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,135.0,5.0,0,0.0,,"line one
line two"
2025-01-03 08:05:02,"Push",53m,"Bench Press",2,135.0,5.0,0,0.0,,
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows.count == 2)
        #expect(export.rows[0].notes == "line one\nline two")
    }

    @Test func matchesColumnsByHeaderNameNotPosition() throws {
        let csv = """
Exercise Name,Reps,Weight,Set Order,Date
"Bench Press",5.0,135.0,1,2025-01-03 08:05:02
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows.count == 1)
        #expect(export.rows[0].exerciseName == "Bench Press")
        #expect(export.rows[0].weight == 135.0)
        #expect(export.rows[0].reps == 5)
    }

    @Test func parsesRPEWhenPresent() throws {
        let csv = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2025-01-03 08:05:02,"Push",53m,"Bench Press",1,135.0,5.0,0,0.0,8.5
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows[0].rpe == 8.5)
        #expect(try StrongCSVParser().parse(Self.sampleCSV).rows[0].rpe == nil)
    }

    @Test func parsesAllThreeDateFormats() throws {
        let csv = """
Date,Exercise Name,Set Order,Weight,Reps
2025-01-03 08:05:02,"A",1,100,5
2025-01-04T09:00:00,"B",1,100,5
2025-01-05 10:30,"C",1,100,5
"""
        let export = try StrongCSVParser().parse(csv)
        #expect(export.rows.count == 3)
        let calendar = {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: "UTC")!
            return c
        }()
        #expect(calendar.component(.minute, from: export.rows[2].date) == 30)
    }

    // MARK: - Errors

    @Test func emptyInputThrowsMissingHeader() {
        #expect(throws: StrongCSVParser.ParseError.missingHeader) {
            try StrongCSVParser().parse("")
        }
    }

    @Test func absentRequiredColumnThrows() {
        let csv = """
Date,Workout Name,Exercise Name,Set Order,Reps
2025-01-03 08:05:02,"Push","Bench Press",1,5.0
"""
        #expect(throws: StrongCSVParser.ParseError.missingColumn(name: "Weight")) {
            try StrongCSVParser().parse(csv)
        }
    }

    @Test func malformedDateThrowsWithRecordNumber() {
        let csv = """
Date,Exercise Name,Set Order,Weight,Reps
not-a-date,"Bench Press",1,135.0,5.0
"""
        #expect(throws: StrongCSVParser.ParseError.malformedDate(value: "not-a-date", record: 2)) {
            try StrongCSVParser().parse(csv)
        }
    }

    @Test func malformedSetOrderThrows() {
        let csv = """
Date,Exercise Name,Set Order,Weight,Reps
2025-01-03 08:05:02,"Bench Press",X,135.0,5.0
"""
        #expect(throws: StrongCSVParser.ParseError.malformedNumber(field: "Set Order", value: "X", record: 2)) {
            try StrongCSVParser().parse(csv)
        }
    }
}
