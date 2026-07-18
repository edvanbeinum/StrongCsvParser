#!/usr/bin/env swift
// Generates the synthetic Strong-export fixture used by the end-to-end test.
//
// Deterministic (seeded): rerunning produces the identical file. The output
// mirrors the structure of a real Strong export — same header, quoting style,
// W/D set-order codes, empty RPE, zero Distance/Seconds — with entirely
// synthetic dates, weights, and session composition.
//
// Usage: swift Scripts/generate-fixture.swift
// Writes: Tests/StrongCsvParserTests/Resources/strong_workouts_sample.csv

import Foundation

/// Seeded PRNG (SplitMix64) — Swift's SystemRandomNumberGenerator can't be
/// seeded, and the fixture must be reproducible on every machine.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

var rng = SplitMix64(seed: 42)

func pick<T>(_ options: [T]) -> T { options.randomElement(using: &rng)! }
func sample<T>(_ options: [T], count: Int) -> [T] {
    options.shuffled(using: &rng).prefix(count).map { $0 }
}
func plateRound(_ x: Double) -> Double { (x / 5).rounded() * 5 }

// Standard Strong catalog names (not user data), grouped by workout day,
// with a plausible working-weight range in lb.
let workouts: [(name: String, exercises: [(String, Double, Double)])] = [
    ("Push", [
        ("Bench Press (Barbell)", 95, 185),
        ("Overhead Press (Barbell)", 45, 115),
        ("Incline Bench Press (Dumbbell)", 30, 70),
        ("Chest Press (Machine)", 90, 180),
        ("Triceps Pushdown (Cable - Straight Bar)", 40, 90),
        ("Lateral Raise (Dumbbell)", 10, 30),
        ("Chest Dip", 0, 45),
    ]),
    ("Pull", [
        ("Deadlift (Barbell)", 135, 315),
        ("Bent Over Row (Barbell)", 95, 185),
        ("Lat Pulldown (Cable)", 90, 160),
        ("Seated Row (Cable)", 90, 160),
        ("Face Pull (Cable)", 30, 70),
        ("Bicep Curl (Cable)", 30, 70),
        ("Back Extension (Machine)", 90, 160),
    ]),
    ("Legs", [
        ("Squat (Barbell)", 135, 275),
        ("Front Squat (Barbell)", 95, 185),
        ("Leg Press", 180, 400),
        ("Romanian Deadlift (Barbell)", 95, 205),
        ("Leg Extension (Machine)", 70, 150),
        ("Seated Leg Curl (Machine)", 70, 150),
        ("Calf Press on Leg Press", 140, 270),
    ]),
]

// Dates are computed in UTC so the fixture is identical on any machine.
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "UTC")!
let start = calendar.date(from: DateComponents(year: 2024, month: 2, day: 5))!
let end = calendar.date(from: DateComponents(year: 2025, month: 6, day: 30))!
let totalDays = calendar.dateComponents([.day], from: start, to: end).day!

let dateFormatter = DateFormatter()
dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
dateFormatter.timeZone = TimeZone(identifier: "UTC")!
dateFormatter.locale = Locale(identifier: "en_US_POSIX")

var rows: [String] = []
var day = start
var cycleIdx = 0
while true {
    // Train ~4 days/week: skip days with varying rest gaps.
    day = calendar.date(byAdding: .day, value: pick([1, 1, 2, 2, 3]), to: day)!
    if day > end { break }
    let workout = workouts[cycleIdx % workouts.count]
    cycleIdx += 1
    let started = calendar.date(
        bySettingHour: pick([6, 7, 8, 17, 18]),
        minute: Int.random(in: 0..<60, using: &rng),
        second: Int.random(in: 0..<60, using: &rng),
        of: day
    )!
    let dateStr = dateFormatter.string(from: started)
    let duration = "\(Int.random(in: 40..<80, using: &rng))m"

    let exercises = sample(workout.exercises, count: Int.random(in: 4...6, using: &rng))
    for (exIdx, (name, lo, hi)) in exercises.enumerated() {
        // Weight drifts upward over the date range, with per-session jitter.
        let elapsed = calendar.dateComponents([.day], from: start, to: day).day!
        let progress = Double(elapsed) / Double(totalDays)
        var top = plateRound(lo + (hi - lo) * (0.4 + 0.6 * progress) + Double.random(in: -10...10, using: &rng))
        top = max(plateRound(lo), min(plateRound(hi), top))

        func add(_ order: String, _ weight: Double, _ reps: Int) {
            rows.append(String(
                format: "%@,\"%@\",%@,\"%@\",%@,%.1f,%.1f,0,0.0,",
                dateStr, workout.name, duration, name, order, weight, Double(reps)
            ))
        }

        // First exercise of a session usually gets warmup sets.
        if exIdx == 0 && Double.random(in: 0..<1, using: &rng) < 0.8 {
            add("W", plateRound(top * 0.5), Int.random(in: 8..<12, using: &rng))
            if Double.random(in: 0..<1, using: &rng) < 0.4 {
                add("W", plateRound(top * 0.7), Int.random(in: 5..<8, using: &rng))
            }
        }
        let nSets = pick([3, 3, 4, 4, 4, 5])
        for s in 1...nSets {
            add(String(s), top, Int.random(in: 5..<13, using: &rng))
        }
        // Occasional drop set to close out an isolation movement.
        if exIdx >= 3 && Double.random(in: 0..<1, using: &rng) < 0.12 {
            add("D", plateRound(top * 0.6), Int.random(in: 12..<25, using: &rng))
        }
    }
}

let header = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE"
let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let out = scriptDir
    .deletingLastPathComponent()
    .appendingPathComponent("Tests/StrongCsvParserTests/Resources/strong_workouts_sample.csv")
try FileManager.default.createDirectory(
    at: out.deletingLastPathComponent(), withIntermediateDirectories: true
)
try (header + "\n" + rows.joined(separator: "\n") + "\n")
    .write(to: out, atomically: true, encoding: .utf8)
let sessions = Set(rows.map { $0.split(separator: ",")[0] }).count
print("wrote \(out.lastPathComponent): \(rows.count) rows, \(sessions) sessions")
