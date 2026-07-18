# StrongCsvParser

A small, dependency-free Swift package that parses the [Strong](https://www.strong.app) workout app's CSV export.

Every workout app that offers "import from Strong" reimplements this parser — the quoted commas, the `W`/`D` set-order codes, the BOM, the three different date formats, the unit-suffixed weight header. This package is that knowledge, tested, in one place.

## Usage

```swift
import StrongCsvParser

let csv = try String(contentsOf: exportURL, encoding: .utf8)
let export = try StrongCSVParser().parse(csv)

for row in export.rows {
    // Rows from the same workout share the same `date` (session start).
    print(row.date, row.exerciseName, row.setOrder, row.weight, row.reps)
}
```

### Weight units

Strong exports weight in the user's display unit. When the header declares it (`Weight (kg)` / `Weight (lbs)`), `export.weightUnit` reports `.kilograms` or `.pounds`; a plain `Weight` header yields `nil` and your app must decide (e.g. ask the user).

### Set order

`Row.setOrder` is an enum rather than Strong's raw codes:

```swift
switch row.setOrder {
case .warmup:           // Strong's "W"
case .working(let n):   // numbered sets, 1-based
case .dropSet:          // Strong's "D"
}
```

It's `Comparable` — sorting puts warmups first, then working sets by number, then drop sets.

### Options

```swift
// Keep weight-0/rep-0 rows (Strong's cardio & duration-only placeholders
// are dropped by default):
StrongCSVParser(skipsEmptySets: false)

// Interpret Strong's zone-less timestamps in a specific zone (default UTC):
StrongCSVParser(timeZone: .current)
```

## What it handles

- Quoted fields containing commas, escaped quotes (`""`), and multi-line notes
- UTF-8 BOM, LF / CRLF / CR line endings
- Columns matched by header name, not position; extra columns ignored
- `Distance`, `Seconds`, `RPE`, `Notes`, and `Workout Name` surfaced when present
- Typed errors (`ParseError`) with record numbers for malformed input

## Installation

```swift
.package(url: "https://github.com/edvanbeinum/StrongCsvParser.git", from: "1.0.0")
```

Pure Foundation — works on iOS 16+, macOS 13+, and Linux.

## License

MIT
