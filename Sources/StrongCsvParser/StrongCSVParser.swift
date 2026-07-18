import Foundation

/// Parses the Strong app's workout CSV export.
///
/// Expected columns (matched by header name, order-independent):
/// Date, Workout Name, Duration, Exercise Name, Set Order, Weight, Reps,
/// Distance, Seconds, Notes, Workout Notes, RPE. Only Date, Exercise Name,
/// Set Order, Weight, and Reps are required.
///
/// Strong exports weight in the user's display unit. When the header carries
/// a unit suffix — "Weight (kg)" or "Weight (lbs)" — the parser reports it in
/// `Export.weightUnit`; a plain "Weight" header yields `nil` and the consumer
/// must decide.
public struct StrongCSVParser: Sendable {

    /// The result of parsing one export file.
    public struct Export: Equatable, Sendable {
        /// Unit of `Row.weight`, when the header declared one.
        public let weightUnit: WeightUnit?
        public let rows: [Row]

        public init(weightUnit: WeightUnit?, rows: [Row]) {
            self.weightUnit = weightUnit
            self.rows = rows
        }
    }

    public enum WeightUnit: String, Equatable, Sendable {
        case kilograms = "kg"
        case pounds = "lbs"
    }

    /// A set's position within its exercise. Strong writes "W" for warmup
    /// sets, a 1-based number for working sets, and "D" for drop sets.
    /// Ordered warmup < working < dropSet, working sets by number.
    public enum SetOrder: Hashable, Comparable, Sendable {
        case warmup
        case working(Int)
        case dropSet

        private var rank: (Int, Int) {
            switch self {
            case .warmup: return (0, 0)
            case .working(let n): return (1, n)
            case .dropSet: return (2, 0)
            }
        }

        public static func < (lhs: SetOrder, rhs: SetOrder) -> Bool {
            lhs.rank < rhs.rank
        }
    }

    /// One set. Strong emits one CSV row per set; rows belonging to the same
    /// workout share the same `date` (the session start).
    public struct Row: Equatable, Sendable {
        public let date: Date
        public let workoutName: String?
        public let exerciseName: String
        public let setOrder: SetOrder
        /// In the unit reported by `Export.weightUnit` (or unknown when nil).
        public let weight: Double
        public let reps: Int
        public let distance: Double?
        public let seconds: Double?
        public let rpe: Double?
        public let notes: String?

        public init(
            date: Date,
            workoutName: String? = nil,
            exerciseName: String,
            setOrder: SetOrder,
            weight: Double,
            reps: Int,
            distance: Double? = nil,
            seconds: Double? = nil,
            rpe: Double? = nil,
            notes: String? = nil
        ) {
            self.date = date
            self.workoutName = workoutName
            self.exerciseName = exerciseName
            self.setOrder = setOrder
            self.weight = weight
            self.reps = reps
            self.distance = distance
            self.seconds = seconds
            self.rpe = rpe
            self.notes = notes
        }
    }

    public enum ParseError: LocalizedError, Equatable {
        case missingHeader
        case missingColumn(name: String)
        case malformedDate(value: String, record: Int)
        case malformedNumber(field: String, value: String, record: Int)

        public var errorDescription: String? {
            switch self {
            case .missingHeader:
                return "CSV file is empty or missing its header row."
            case .missingColumn(let name):
                return "CSV header is missing the required \"\(name)\" column."
            case .malformedDate(let value, let record):
                return "Couldn't parse date in record \(record): \"\(value)\""
            case .malformedNumber(let field, let value, let record):
                return "Couldn't parse \(field) in record \(record): \"\(value)\""
            }
        }
    }

    /// When true (the default), rows with zero weight AND zero reps are
    /// dropped — Strong emits these as placeholders for cardio/duration-only
    /// entries. Set to false to receive every row.
    public var skipsEmptySets: Bool

    /// Strong writes timestamps with no zone information. Dates are
    /// interpreted in this zone; UTC by default so results don't shift with
    /// the device's locale.
    public var timeZone: TimeZone

    public init(skipsEmptySets: Bool = true, timeZone: TimeZone = TimeZone(identifier: "UTC")!) {
        self.skipsEmptySets = skipsEmptySets
        self.timeZone = timeZone
    }

    public func parse(_ csv: String) throws -> Export {
        // Strip BOM if present.
        let cleaned = csv.hasPrefix("\u{FEFF}") ? String(csv.dropFirst()) : csv
        let records = Self.records(from: cleaned)
        guard let header = records.first else { throw ParseError.missingHeader }

        let columns = try ColumnMap(header: header)
        let formatters = dateFormatters()

        var rows: [Row] = []
        for (index, record) in records.enumerated().dropFirst() {
            let recordNumber = index + 1
            func field(_ column: Int?) -> String? {
                guard let column, column < record.count else { return nil }
                let value = record[column].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }

            // Records too short to hold the required columns are silently
            // skipped, matching Strong's own trailing-junk tolerance.
            guard record.count > columns.reps else { continue }

            let dateString = field(columns.date) ?? ""
            guard let date = Self.parseDate(dateString, formatters: formatters) else {
                throw ParseError.malformedDate(value: dateString, record: recordNumber)
            }

            let orderString = field(columns.setOrder) ?? ""
            let setOrder: SetOrder
            switch orderString {
            case "W": setOrder = .warmup
            case "D": setOrder = .dropSet
            default:
                guard let number = Int(orderString) else {
                    throw ParseError.malformedNumber(field: "Set Order", value: orderString, record: recordNumber)
                }
                setOrder = .working(number)
            }

            let weightString = field(columns.weight) ?? "0"
            guard let weight = Double(weightString) else {
                throw ParseError.malformedNumber(field: "Weight", value: weightString, record: recordNumber)
            }
            let repsString = field(columns.reps) ?? "0"
            guard let reps = Double(repsString) else {
                throw ParseError.malformedNumber(field: "Reps", value: repsString, record: recordNumber)
            }

            if skipsEmptySets && weight == 0 && reps == 0 { continue }

            rows.append(Row(
                date: date,
                workoutName: field(columns.workoutName),
                exerciseName: field(columns.exerciseName) ?? "",
                setOrder: setOrder,
                weight: weight,
                reps: Int(reps),
                distance: field(columns.distance).flatMap(Double.init),
                seconds: field(columns.seconds).flatMap(Double.init),
                rpe: field(columns.rpe).flatMap(Double.init),
                notes: field(columns.notes)
            ))
        }
        return Export(weightUnit: columns.weightUnit, rows: rows)
    }

    // MARK: - Header mapping

    private struct ColumnMap {
        let date: Int
        let workoutName: Int?
        let exerciseName: Int
        let setOrder: Int
        let weight: Int
        let weightUnit: WeightUnit?
        let reps: Int
        let distance: Int?
        let seconds: Int?
        let rpe: Int?
        let notes: Int?

        init(header: [String]) throws {
            let names = header.map {
                $0.trimmingCharacters(in: .whitespaces).lowercased()
            }
            func find(_ name: String) -> Int? {
                names.firstIndex { $0 == name || $0.hasPrefix(name + " (") }
            }
            func require(_ name: String, _ display: String) throws -> Int {
                guard let index = find(name) else {
                    throw ParseError.missingColumn(name: display)
                }
                return index
            }

            date = try require("date", "Date")
            workoutName = find("workout name")
            exerciseName = try require("exercise name", "Exercise Name")
            setOrder = try require("set order", "Set Order")
            weight = try require("weight", "Weight")
            reps = try require("reps", "Reps")
            distance = find("distance")
            seconds = find("seconds")
            rpe = find("rpe")
            notes = find("notes")

            let weightHeader = names[weight]
            if weightHeader.contains("(kg") {
                weightUnit = .kilograms
            } else if weightHeader.contains("(lb") {
                weightUnit = .pounds
            } else {
                weightUnit = nil
            }
        }
    }

    // MARK: - Dates

    private func dateFormatters() -> [DateFormatter] {
        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm",
        ]
        return formats.map { format in
            let f = DateFormatter()
            f.dateFormat = format
            f.timeZone = timeZone
            f.locale = Locale(identifier: "en_US_POSIX")
            return f
        }
    }

    private static func parseDate(_ string: String, formatters: [DateFormatter]) -> Date? {
        for formatter in formatters {
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }

    // MARK: - CSV tokenizer

    /// Splits raw CSV text into records of fields. Handles quoted fields
    /// containing commas, escaped quotes (""), and newlines inside quotes —
    /// Strong's Notes columns can be multi-line. Blank records are dropped.
    private static func records(from text: String) -> [[String]] {
        var records: [[String]] = []
        var fields: [String] = []
        var current = ""
        var inQuotes = false

        func endField() {
            fields.append(current)
            current = ""
        }
        func endRecord() {
            endField()
            if !(fields.count == 1 && fields[0].isEmpty) {
                records.append(fields)
            }
            fields = []
        }

        var i = text.startIndex
        while i < text.endIndex {
            let char = text[i]
            if inQuotes {
                if char == "\"" {
                    let next = text.index(after: i)
                    if next < text.endIndex, text[next] == "\"" {
                        current.append("\"")
                        i = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    current.append(char)
                }
            } else {
                switch char {
                case "\"":
                    inQuotes = true
                case ",":
                    endField()
                // "\r\n" is a single Character in Swift (one grapheme
                // cluster), so it needs its own case.
                case "\n", "\r", "\r\n":
                    endRecord()
                default:
                    current.append(char)
                }
            }
            i = text.index(after: i)
        }
        if !current.isEmpty || !fields.isEmpty {
            endRecord()
        }
        return records
    }
}
