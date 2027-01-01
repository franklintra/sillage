#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["fitparse==1.2.0", "garmin-fit-sdk"]
# ///
"""Checks the files that the app wrote in the simulator from the data of App/Seed.swift.

Usage: Tools/check-simulator.py FOLDER     (Library/Application Support/Waiting of the app)
"""
import json
import sys
from pathlib import Path

from fitparse import FitFile
from garmin_fit_sdk import Decoder, Stream

folder = Path(sys.argv[1])
bad = 0


def check(what, got, want, near=0.0):
    global bad
    ok = got is not None and abs(got - want) <= near if isinstance(want, float) else got == want
    print("ok  " if ok else "FAIL", what, got, "" if ok else f"(not {want})")
    bad += not ok


if (folder / "undetermined").exists():
    print("measures without an answer to the permission:", (folder / "undetermined").read_text() or "none")
check("the run ended", (folder / "done").read_text(), "done")
files = sorted((folder / "Workouts").glob("*.fit"))
check("workouts", [f.name[18:].rsplit("-", 1)[0] for f in files], ["Running", "Swimming", "Strength Training"])
data = {}
for f in files:
    decoder = Decoder(Stream.from_file(str(f)))
    check(f"{f.name}: integrity", decoder.check_integrity(), True)
    check(f"{f.name}: Garmin reads it", decoder.read()[1], [])
    messages = data[f.name[18:].rsplit("-", 1)[0]] = {}
    for m in FitFile(str(f)).get_messages():
        messages.setdefault(m.name, []).append({x.name: x.value for x in m.fields if x.value is not None})

run = data["Running"]
s = run["session"][0]
for key, want, near in [("total_distance", 5400.0, 1), ("total_timer_time", 1800.0, 0.1), ("total_calories", 400.0, 1), ("avg_heart_rate", 140.0, 1),
                        ("avg_running_cadence", 90.0, 1), ("avg_power", 250.0, 1), ("enhanced_avg_speed", 3.0, 0.01), ("avg_step_length", 1000.0, 1),
                        ("avg_stance_time", 240.0, 1), ("avg_vertical_oscillation", 90.0, 1), ("avg_temperature", -3.0, 0), ("total_ascent", 100.0, 5)]:
    check(f"run {key}", s.get(key), want, near)
check("run records", len(run["record"]), 1801)
check("run has a route", sum("position_lat" in r for r in run["record"]) > 1790, True)
check("run laps", [round(x["total_distance"], -1) for x in run["lap"]], [1000] * 5 + [400])

swim = data["Swimming"]
check("swim lengths", [x["length_type"] for x in swim["length"]], ["active", "active", "idle", "active", "active", "idle"])
check("swim strokes", [x.get("total_strokes") for x in swim["length"]], [20, 20, None, 20, 20, None])
check("swim style", swim["length"][0]["swim_stroke"], "freestyle")
check("swim pool", swim["session"][0]["pool_length"], 50.0, 0.01)
check("strap heart", data["Strength Training"]["session"][0]["avg_heart_rate"], 110)

days = {p.stem: {m["name"]: m for m in json.loads(p.read_text())["data"]["metrics"]} for p in (folder / "Metrics").glob("*.json")}
day = days[files[0].name[:10]]
print("measures:", {k: len(v["data"]) for k, v in day.items()})
check("vo2", day["vo2_max"]["data"][0]["qty"], 51.5, 1e-6)
check("resting", day["resting_heart_rate"]["data"][0]["qty"], 48.0, 1e-6)
check("oxygen, in percent", day["blood_oxygen_saturation"]["data"][0]["qty"], 97.0, 1e-6)
check("steps", sum(e["qty"] for e in day["step_count"]["data"]), 6000.0, 1)
check("sleep", sorted((e["value"], round(e["qty"], 2)) for e in day["sleep_analysis"]["data"]), [("awake", 0.1), ("core", 2.0), ("deep", 1.0), ("rem", 1.9)])
print("FAILED" if bad else "the export is right")
sys.exit(bool(bad))
