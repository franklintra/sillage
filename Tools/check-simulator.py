#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["fitparse==1.2.0", "garmin-fit-sdk", "openpyxl==3.1.5", "pypdf>=6", "pypdfium2>=5", "pillow>=11", "gpxpy==1.6.2"]
# ///
"""Checks the files that the app wrote in the simulator from the data of App/Seed.swift.

Usage: Tools/check-simulator.py FOLDER [PICTURES]
FOLDER is Library/Application Support/Waiting of the app: the files of the sync, and the exports in `exports`.
The pages of the PDFs go to PICTURES as PNG files.
"""
import csv
import datetime as dt
import json
import sys
import unicodedata
from pathlib import Path

import gpxpy
import pypdfium2
from fitparse import FitFile
from garmin_fit_sdk import Decoder, Stream
from openpyxl import load_workbook
from pypdf import PdfReader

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
# The day that the seed fills with round numbers is the one with the swim. The other days are for the screens.
every = sorted((folder / "Workouts").glob("*.fit"))
checked = next(f.name[:10] for f in every if "Swimming" in f.name)
files = [f for f in every if f.name.startswith(checked)]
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
day = days[checked]
print("measures:", {k: len(v["data"]) for k, v in day.items()})
check("vo2", day["vo2_max"]["data"][0]["qty"], 51.5, 1e-6)
check("resting", day["resting_heart_rate"]["data"][0]["qty"], 48.0, 1e-6)
check("oxygen, in percent", day["blood_oxygen_saturation"]["data"][0]["qty"], 97.0, 1e-6)
check("steps", sum(e["qty"] for e in day["step_count"]["data"]), 6000.0, 1)
check("sleep", sorted((e["value"], round(e["qty"], 2)) for e in day["sleep_analysis"]["data"]), [("awake", 0.1), ("core", 2.0), ("deep", 1.0), ("rem", 1.9)])

# The seed plays an update that adds three measures after the history, with the heart rate variability turned off since.
flow = {d: m["menstrual_flow"]["data"][0] for d, m in days.items() if "menstrual_flow" in m}
if flow:
    check("days that the update completed", [(e["value"], e["cycle_start"]) for _, e in sorted(flow.items())], [("1", True)] + [("1", False)] * 4 + [("5", False)])
    check("they keep what they had", all({"heart_rate_variability", "step_count", "sleep_analysis"} <= set(days[d]) for d in flow), True)

# The exports: the same numbers in each format, and the same as in the files of the sync.
exports = folder / "exports"


def found(name, pattern):
    return sorted((exports / name).glob(pattern))


def table(path):
    with open(path, encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def pdf(name):
    path = next(iter(found(name, "*.pdf")), None)
    if path is None:
        check(f"{name}: a PDF", None, "one")
        return [], ""
    pages = [page.extract_text() for page in PdfReader(path).pages]
    if len(sys.argv) > 2:
        pictures = Path(sys.argv[2])
        pictures.mkdir(parents=True, exist_ok=True)
        for number, page in enumerate(pypdfium2.PdfDocument(path), 1):
            page.render(scale=1.7).to_pil().save(pictures / f"{name}-{number:02}.png")
    # A font joins "fi" in one sign, and French has its own spaces.
    return pages, unicodedata.normalize("NFKC", "\n".join(pages))


def near(what, got, want, by):
    check(what, None if got in (None, "") else float(got), float(want), by)


if exports.exists():
    for path in exports.rglob("error-*"):
        check(path.relative_to(exports), path.read_text(), "no error")
    steps = {d: sum(e["qty"] for e in m["step_count"]["data"]) for d, m in days.items() if "step_count" in m}

    rows = {r["Date"]: r for r in table(found("csv", "measures.csv")[0])}
    print("CSV columns:", list(rows[checked]))
    check("CSV days", len(rows), 30)
    for name, column, want, by in [("steps", "Steps", 6000, 1), ("resting", "Resting heart rate (/min)", 48, 0.01), ("vo2", "VO2 max (ml/(kg·min))", 51.5, 0.01),
                                   ("sleep", "Sleep (h)", 4.9, 0.01), ("deep sleep", "Sleep: Deep sleep (h)", 1, 0.01), ("core sleep", "Sleep: Core sleep (h)", 2, 0.01),
                                   ("REM sleep", "Sleep: REM sleep (h)", 1.9, 0.01), ("awake", "Sleep: Awake (h)", 0.1, 0.01)]:
        near(f"CSV {name}", rows[checked][column], want, by)
    off = {d: (r["Steps"], steps.get(d)) for d, r in rows.items() if abs(float(r["Steps"] or 0) - steps.get(d, 0)) > 1}
    check("CSV steps of each day are those of the sync", off, {})

    book = load_workbook(found("xlsx", "*.xlsx")[0])
    check("Excel sheets", book.sheetnames, ["Summary", "Workouts", "Measures"])
    lines = [[c.value for c in row] for row in book["Measures"].iter_rows()]
    check("Excel columns are those of the CSV", lines[0], list(rows[checked]))
    at = next(line for line in lines if isinstance(line[0], dt.datetime) and f"{line[0]:%Y-%m-%d}" == checked)
    check("Excel day is that of the CSV", [v for v in at[1:]], [float(v) if v else None for v in list(rows[checked].values())[1:]])
    sessions = {row[2].value: row for row in book["Workouts"].iter_rows(min_row=2) if f"{row[0].value:%Y-%m-%d}" == checked}
    check("Excel workouts", sorted(sessions), ["Running", "Strength Training", "Swimming"])
    near("Excel run, km", sessions["Running"][5].value, 5.4, 0.001)
    near("Excel run, heart rate", sessions["Running"][9].value, 140, 1)
    near("Excel run, kcal", sessions["Running"][11].value, 400, 1)

    data = json.loads(found("json", "*.json")[0].read_bytes())["data"]
    metrics = {m["name"]: m for m in data["metrics"]}
    near("JSON steps", next(e["qty"] for e in metrics["step_count"]["data"] if e["date"].startswith(checked)), 6000, 1)
    check("JSON workouts are those of the CSV", len(data["workouts"]), len(table(found("csv", "workouts.csv")[0])))
    text = found("markdown", "*.md")[0].read_text()
    check("Markdown day", f"| {checked} | " in text, True)

    for name, kind in [("gpx", "gpx"), ("workout", "gpx")]:
        for path in found(name, f"*.{kind}"):
            track = gpxpy.parse(path.read_text()).tracks[0]
            check(f"{path.name}: points", sum(len(s.points) for s in track.segments) > 500, True)
    near("GPX of the run, m", gpxpy.parse(found("workout", "*.gpx")[0].read_text()).length_2d(), 5400, 10)
    check("TCX files", len(found("tcx", "*.tcx")), len(data["workouts"]))
    check("FIT files", len(found("fit", "*.fit")), len(data["workouts"]))
    for path in found("fit", f"{checked}*.fit") + found("workout", "*.fit"):
        twin = folder / "Workouts" / path.name
        check(f"{path.name}: the bytes of the sync", twin.exists() and path.read_bytes() == twin.read_bytes(), True)

    near("minutes of steps", sum(float(r["Steps"]) for r in table(found("minute", "step_count.csv")[0])), 6000, 1)
    near("minutes asleep", sum(float(r["Sleep (h)"]) for r in table(found("minute", "sleep_analysis.csv")[0]) if not r["Type"]), 4.9, 0.01)
    near("minutes of deep sleep", sum(float(r["Sleep (h)"]) for r in table(found("minute", "sleep_analysis.csv")[0]) if r["Type"] == "Deep sleep"), 1, 0.01)

    def total(rows, column):
        return sum(float(r[column] or 0) for r in rows)

    noted = table(found("events", "measures.csv")[0])
    print("CSV columns of the events:", list(noted[0]))
    for column, want in [("Menstrual flow", 5), ("Menstrual flow: unspecified", 5), ("Menstrual flow: cycle start", 1), ("Headache", 2), ("Headache: severe", 1), ("Headache: mild", 1)]:
        near(f"events: {column}", total(noted, column), want, 0)
    check("events: words of a state of mind", [r["State of mind, Details"] for r in noted if r["State of mind"]], ["calm, family, happy", "calm, work"])
    check("events, every reading", sorted(r["Type"] for r in table(found("events-raw", "headache.csv")[0])), ["mild", "not present", "severe"])
    pages, text = pdf("events")
    last = dt.date.fromisoformat(checked) - dt.timedelta(1)
    check("PDF of a period that is over: name", found("events", "*.pdf")[0].name, f"Health report {last - dt.timedelta(24)} {last}.pdf")
    for what in ["5 of 25", "2 of 25", "unspecified (5)", "severe (1)", "calm (2)", "Deep"]:
        check(f"PDF of events holds {what!r}", what in text, True)
    raw = {m["name"]: m["data"] for m in json.loads(found("raw", "*.json")[0].read_bytes())["data"]["metrics"]}
    check("raw sleep", sorted(e["value"] for e in raw["sleep_analysis"]), ["awake", "core", "deep", "rem"])
    check("raw sources", all(e["source"] for entries in raw.values() for e in entries), True)

    pages, text = pdf("pdf")
    print("PDF pages:", len(pages))
    whole = [float(r["Steps"]) for d, r in rows.items() if r["Steps"] and d != max(rows)]
    check("PDF pages", len(pages) >= 5, True)
    for what in ["Resting heart rate", "These numbers come from Apple Health", f"{sum(whole) / len(whole):,.0f}", "5.40 km", "30:00", f"Page 1 of {len(pages)}"]:
        check(f"PDF holds {what!r}", what in text, True)
    check("PDF: the heart rate that is not tied to its workout", "40:00 – 110 110 210" in " ".join(text.split()), True)
    pages, text = pdf("workout")
    check("PDF of a workout: pages", len(pages), 1)
    for what in ["Running", "5.40 km", "5:33 /km", "400 kcal", "140", "Heart rate zones", "Splits"]:
        check(f"PDF of a workout holds {what!r}", what in text, True)
    if (exports / "report").exists():
        pages, text = pdf("report")
        for what in ["Fréquence cardiaque au repos", "Course à pied", "5,40 km", f"Page 1 sur {len(pages)}"]:
            check(f"PDF in French holds {what!r}", what in text, True)
        for what in ["Average", "Heart rate", "Running", "Lowest", "Workouts"]:
            check(f"PDF in French has no {what!r}", what in text, False)
else:
    check("the exports", "missing", "there")
print("FAILED" if bad else "the export is right")
sys.exit(bool(bad))
