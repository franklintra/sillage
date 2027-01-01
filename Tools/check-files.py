#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["fitparse==1.2.0", "garmin-fit-sdk"]
# ///
"""Reads the files of `sillage-samples` with two FIT readers that are not ours, and checks every number.

Usage: swift run --package-path SillageKit sillage-samples build/samples && Tools/check-files.py build/samples
"""
import json
import sys
from pathlib import Path

from fitparse import FitFile
from garmin_fit_sdk import Decoder, Stream

folder = Path(sys.argv[1])
failures = 0


def check(what, got, want, near=0.0):
    global failures
    ok = got == want if not isinstance(want, float) else got is not None and abs(got - want) <= near
    if not ok:
        failures += 1
        print(f"FAIL {what}: {got!r}, not {want!r}")


def load(name):
    path = next(p for p in folder.iterdir() if name in p.name)
    decoder = Decoder(Stream.from_file(str(path)))
    check(f"{name}: is FIT", decoder.is_fit(), True)
    check(f"{name}: integrity", decoder.check_integrity(), True)
    _, errors = decoder.read()
    check(f"{name}: Garmin reads it", errors, [])
    out = {}
    for message in FitFile(str(path)).get_messages():
        out.setdefault(message.name, []).append({f.name: f.value for f in message.fields if f.value is not None})
    print(f"{path.name}: " + ", ".join(f"{k} {len(v)}" for k, v in out.items()))
    return out


run = load("-Running-")
s = run["session"][0]
for key, want in {"sport": "running", "total_distance": 5400.0, "total_timer_time": 1800.0, "total_calories": 400, "avg_heart_rate": 140,
                  "max_heart_rate": 160, "min_heart_rate": 120, "avg_running_cadence": 90, "avg_power": 250, "enhanced_avg_speed": 3.0,
                  "avg_step_length": 1000.0, "avg_stance_time": 240.0, "avg_vertical_oscillation": 90.0, "avg_vertical_ratio": 9.0,
                  "total_strides": 2700, "avg_temperature": -3, "num_laps": 6, "SESSION ACTIVITY TYPE": 37, "SESSION INDOOR": 0,
                  "SESSION WEATHER HUMIDITY": 6400, "AVG METs": 950, "RESTING ENERGY": 40}.items():
    check(f"run session {key}", s.get(key), want, 0.01)
check("run start", str(s["start_time"]), "2026-06-01 06:00:00")
check("run climb", s["total_ascent"], 100.0, 4)
check("run records", len(run["record"]), 1801)
r = run["record"][100]
check("run latitude", r["position_lat"] * 180 / 2**31, 47 + 300 / 111195, 1e-5)
check("run longitude", r["position_long"] * 180 / 2**31, 8.5, 1e-6)
check("run altitude", r["enhanced_altitude"], 405.6, 0.2)
check("run distance", r["distance"], 300.0, 0.1)
check("run laps", [round(lap["total_distance"]) for lap in run["lap"]], [1000] * 5 + [400])
check("run lap triggers", [lap["lap_trigger"] for lap in run["lap"]], ["distance"] * 5 + ["session_end"])
check("run lap time", run["lap"][0]["total_timer_time"], 1000 / 3, 0.01)
check("run lap heart", [lap["avg_heart_rate"] for lap in run["lap"]], [120, 120, 132, 160, 160, 160])

swim = load("-Swimming-")
s = swim["session"][0]
for key, want in {"sport": "swimming", "sub_sport": "lap_swimming", "pool_length": 50.0, "num_active_lengths": 4, "total_distance": 200.0,
                  "total_moving_time": 200.0, "enhanced_avg_speed": 200 / 300, "avg_cadence": 16, "num_laps": 2}.items():
    check(f"swim session {key}", s.get(key), want, 0.01)
check("swim strokes", s.get("total_strokes") or s.get("total_cycles"), 80)
check("swim lengths", [x["length_type"] for x in swim["length"]], ["active", "active", "idle", "active", "active", "idle"])
check("swim rest", swim["length"][2]["total_timer_time"], 30.0, 0.01)
check("swim length", {k: swim["length"][0][k] for k in ("total_strokes", "avg_swimming_cadence", "avg_speed", "swim_stroke")},
      {"total_strokes": 20, "avg_swimming_cadence": 24, "avg_speed": 1.0, "swim_stroke": "freestyle"})
check("swim laps", [(x["num_lengths"], x["first_length_index"]) for x in swim["lap"]], [(2, 0), (2, 3)])

ride = load("-Indoor Cycling-")
s = ride["session"][0]
for key, want in {"sport": "cycling", "sub_sport": "indoor_cycling", "total_timer_time": 3000.0, "total_elapsed_time": 3600.0,
                  "avg_cadence": 90, "avg_power": 200, "enhanced_avg_speed": 10.0, "total_distance": 30000.0}.items():
    check(f"ride session {key}", s.get(key), want, 0.01)
check("ride records: none in the pause", len(ride["record"]), 3001, 0)
check("ride events", [e["event_type"] for e in ride["event"]], ["start", "stop", "start", "stop_all"])

strap = load("-Strength Training-")
check("strap hole", 2100 <= len(strap["record"]) <= 2116, True)
check("strap has no distance", "total_distance" in strap["session"][0], False)
check("strap has no speed", any("enhanced_speed" in x for x in strap["record"]), False)

empty = load("-Yoga-")
check("empty", ("record" in empty, empty["session"][0]["total_timer_time"]), (False, 1200.0))

day = json.loads((folder / "2026-06-01.json").read_text())
names = [m["name"] for m in day["data"]["metrics"]]
check("day", "uv_exposure" in names, False)
check("day entry", day["data"]["metrics"][names.index("vo2_max")]["data"],
      [{"date": "2026-06-01 09:00:00 +0200", "qty": 51.5, "source": "Apple\xa0Watch"}])

print("FAILED" if failures else "all files are right")
sys.exit(bool(failures))
