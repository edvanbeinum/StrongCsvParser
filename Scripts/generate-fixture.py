#!/usr/bin/env python3
"""Generates the synthetic Strong-export fixture used by the end-to-end test.

Deterministic (seeded): rerunning produces the identical file. The output
mirrors the structure of a real Strong export — same header, quoting style,
W/D set-order codes, empty RPE, zero Distance/Seconds — with entirely
synthetic dates, weights, and session composition.

Usage: python3 Scripts/generate-fixture.py
Writes: Tests/StrongCsvParserTests/Resources/strong_workouts_sample.csv
"""
import random
from datetime import datetime, timedelta
from pathlib import Path

rng = random.Random(42)

# Standard Strong catalog names (not user data), grouped by workout day.
WORKOUTS = {
    "Push": [
        ("Bench Press (Barbell)", 95, 185),
        ("Overhead Press (Barbell)", 45, 115),
        ("Incline Bench Press (Dumbbell)", 30, 70),
        ("Chest Press (Machine)", 90, 180),
        ("Triceps Pushdown (Cable - Straight Bar)", 40, 90),
        ("Lateral Raise (Dumbbell)", 10, 30),
        ("Chest Dip", 0, 45),
    ],
    "Pull": [
        ("Deadlift (Barbell)", 135, 315),
        ("Bent Over Row (Barbell)", 95, 185),
        ("Lat Pulldown (Cable)", 90, 160),
        ("Seated Row (Cable)", 90, 160),
        ("Face Pull (Cable)", 30, 70),
        ("Bicep Curl (Cable)", 30, 70),
        ("Back Extension (Machine)", 90, 160),
    ],
    "Legs": [
        ("Squat (Barbell)", 135, 275),
        ("Front Squat (Barbell)", 95, 185),
        ("Leg Press", 180, 400),
        ("Romanian Deadlift (Barbell)", 95, 205),
        ("Leg Extension (Machine)", 70, 150),
        ("Seated Leg Curl (Machine)", 70, 150),
        ("Calf Press on Leg Press", 140, 270),
    ],
}
CYCLE = ["Push", "Pull", "Legs"]


def plate_round(x):
    return round(x / 5) * 5


rows = []
day = datetime(2024, 2, 5)
end = datetime(2025, 6, 30)
cycle_idx = 0
while day <= end:
    # Train ~4 days/week: skip days with varying rest gaps.
    day += timedelta(days=rng.choice([1, 1, 2, 2, 3]))
    if day > end:
        break
    workout = CYCLE[cycle_idx % 3]
    cycle_idx += 1
    started = day.replace(
        hour=rng.choice([6, 7, 8, 17, 18]),
        minute=rng.randrange(60),
        second=rng.randrange(60),
    )
    date_str = started.strftime("%Y-%m-%d %H:%M:%S")
    duration = f"{rng.randrange(40, 80)}m"

    exercises = rng.sample(WORKOUTS[workout], k=rng.randrange(4, 7))
    for ex_idx, (name, lo, hi) in enumerate(exercises):
        # Weight drifts upward over the date range, with per-session jitter.
        progress = (day - datetime(2024, 2, 5)).days / (end - datetime(2024, 2, 5)).days
        top = plate_round(lo + (hi - lo) * (0.4 + 0.6 * progress) + rng.uniform(-10, 10))
        top = max(plate_round(lo), min(plate_round(hi), top))

        def add(order, weight, reps):
            rows.append(
                f'{date_str},"{workout}",{duration},"{name}",{order},{weight:.1f},{reps:.1f},0,0.0,'
            )

        # First exercise of a session usually gets warmup sets.
        if ex_idx == 0 and rng.random() < 0.8:
            add("W", plate_round(top * 0.5), rng.randrange(8, 12))
            if rng.random() < 0.4:
                add("W", plate_round(top * 0.7), rng.randrange(5, 8))
        n_sets = rng.choice([3, 3, 4, 4, 4, 5])
        for s in range(1, n_sets + 1):
            add(s, top, rng.randrange(5, 13))
        # Occasional drop set to close out an isolation movement.
        if ex_idx >= 3 and rng.random() < 0.12:
            add("D", plate_round(top * 0.6), rng.randrange(12, 25))

header = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE"
out = Path(__file__).resolve().parent.parent / "Tests/StrongCsvParserTests/Resources/strong_workouts_sample.csv"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(header + "\n" + "\n".join(rows) + "\n")
sessions = len({r.split(",")[0] for r in rows})
print(f"wrote {out.name}: {len(rows)} rows, {sessions} sessions")
