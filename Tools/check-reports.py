#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["openpyxl==3.1.5", "gpxpy==1.6.2", "lxml>=5"]
# ///
"""Reads the exports of `sillage-samples` with readers that are not ours, and checks the numbers.

Usage: Tools/check-reports.py build/samples/reports [SCHEMAS]
SCHEMAS is a folder with Garmin's and Topografix's .xsd files: the GPX and TCX files are then validated too.
"""
import csv
import datetime as dt
import json
import sys
import zipfile
from pathlib import Path

import gpxpy
from lxml import etree
from openpyxl import load_workbook

folder = Path(sys.argv[1])
failures = 0


def check(what, got, want, near=0.0):
    global failures
    ok = got == want if not isinstance(want, float) else got is not None and abs(got - want) <= near
    if not ok:
        failures += 1
        print(f"FAIL {what}: {got!r}, not {want!r}")


def one(grain, pattern):
    return next((folder / grain).glob(pattern))


def rows(path):
    with open(path, encoding="utf-8-sig", newline="") as file:
        return list(csv.reader(file))


# Excel workbooks
for path in folder.glob("*/*.xlsx"):
    with zipfile.ZipFile(path) as archive:
        check(f"{path.name}: ZIP", archive.testzip(), None)
        for name in archive.namelist():
            etree.fromstring(archive.read(name))

book = load_workbook(one("day", "*.xlsx"))
check("day name", one("day", "*.xlsx").name, "Été & santé 2026-06-01 2026-06-30.xlsx")
check("day sheets", book.sheetnames, ["Summary", "Séances", "Measures"])
for sheet, header in (("Summary", 5), ("Séances", 1), ("Measures", 1)):
    check(f"{sheet} header is frozen", book[sheet].freeze_panes, f"A{header + 1}")
    check(f"{sheet} header is bold", all(c.font.b for c in book[sheet][header]), True)
    check(f"{sheet} filter", book[sheet].auto_filter.ref, f"A{header}:{book[sheet].cell(header, book[sheet].max_column).column_letter}{book[sheet].max_row}")
summary = [[c.value for c in row] for row in book["Summary"].iter_rows()]
check("summary title", summary[0][0], "Été & santé")
check("summary period", summary[1][:3], ["Period", dt.datetime(2026, 6, 1), dt.datetime(2026, 6, 30)])
check("summary workouts", summary[2][:2], ["Séances", 5])
check("summary headers", summary[4], ["Measure", "Unit", "Count", "Total", "Average", "Minimum", "Highest"])
check("summary lines", summary[5:], [
    ["Nombre de pas", None, 30, 283500, None, 8000, 10900],
    ["heart rate", "/min", 30, None, 60.5, 45, 179],
    ["weight body mass", "kg", 3, None, 71, 70, 72],
    ["sleep analysis", "h", 30, 217.5, None, 7.25, 7.25],
    ["sleep analysis: Awake", "h", 30, 7.5, None, 0.25, 0.25],
    ["sleep analysis: Core sleep", "h", 30, 120, None, 4, 4],
    ["sleep analysis: Deep sleep", "h", 30, 45, None, 1.5, 1.5],
    ["sleep analysis: REM sleep", "h", 30, 52.5, None, 1.75, 1.75],
    ["headache", None, 2, 3, None, 1, 2],
    ["headache: mild", None, 2, 2, None, 1, 1],
    ["headache: severe", None, 1, 1, None, 1, 1],
    ["state of mind", None, 1, None, 0.375, 0.25, 0.5],
])

headers = ["Date", "End", "Sport", "Source", "Duration", "Distance (km)", "Pace (/km)", "Pace (/100 m)", "Speed (km/h)", "Average heart rate (/min)",
           "Highest heart rate (/min)", "Active energy (kcal)", "Climb (m)", "Average power (W)", "Cadence (/min)"]
workouts = [[c.value for c in row] for row in book["Séances"].iter_rows()]
check("workout headers", workouts[0], headers)
run, swim, ride, strap, empty = workouts[1:]


def seconds(value):
    """openpyxl gives a time of day for a duration below a day."""
    return value.total_seconds() if isinstance(value, dt.timedelta) else value.hour * 3600 + value.minute * 60 + value.second


check("run", run[:4], [dt.datetime(2026, 6, 1, 8), dt.datetime(2026, 6, 1, 8, 30), "Course à pied", "Apple\xa0Watch"])
check("run duration and pace", (seconds(run[4]), round(seconds(run[6]))), (1800, 333))
check("run numbers", [run[5], round(run[8], 2), round(run[9]), *run[10:12], run[13], run[14]], [5.4, 10.8, 140, 160, 400, 250, 180])
check("run climb", run[12], 100.0, 4)
check("swim", [swim[5], seconds(swim[7]), swim[9], swim[11], swim[14]], [0.2, 150, 140, 60, 16])
check("ride", [seconds(ride[4]), *ride[5:7], ride[8], ride[9], ride[13], ride[14]], [3000, 30, None, 36, 150, 200, 90])
check("strap", [strap[3], strap[5], strap[9], strap[11]], ["WHOOP", None, 110, 210])
check("empty", empty[5:], [None] * 10)

measures = [[c.value for c in row] for row in book["Measures"].iter_rows()]
check("measures headers", measures[0], ["Date", "Nombre de pas", "heart rate (/min)", "heart rate, Minimum (/min)", "heart rate, Highest (/min)", "weight body mass (kg)",
                                        "sleep analysis (h)", "sleep analysis: Awake (h)", "sleep analysis: Core sleep (h)", "sleep analysis: Deep sleep (h)",
                                        "sleep analysis: REM sleep (h)", "headache", "headache: mild", "headache: severe",
                                        "state of mind", "state of mind, Minimum", "state of mind, Highest", "state of mind, Details"])
check("measures days", [row[0] for row in measures[1:]], [dt.datetime(2026, 6, 1) + dt.timedelta(i) for i in range(30)])
check("measures day 8", measures[8], [dt.datetime(2026, 6, 8), 8700, 60.5, 45, 157, 71, 7.25, 0.25, 4, 1.5, 1.75] + [None] * 7)
check("measures symptom", measures[4][11:14], [2, 1, 1])
check("measures state of mind", measures[2][14:], [0.375, 0.25, 0.5, "calm, work"])
check("measures hole", measures[9][5], None)
check("date format", book["Measures"]["A2"].number_format.replace("\\", ""), "yyyy-mm-dd")

book = load_workbook(one("minute", "*.xlsx"))
check("minute sheets", book.sheetnames, ["Summary", "heart rate", "Nombre de pas"])
sheet = book["heart rate"]
check("minute rows", sheet.max_row, 1441)
check("minute row", [c.value for c in sheet[92]][1:], [90 - 60 + 60, 50, 130])
check("minute time", abs(sheet["A92"].value - dt.datetime(2026, 6, 1, 1, 30)) < dt.timedelta(milliseconds=10), True)

# A text with a formula, signs of XML, a control character, and the escape of Excel itself
odd = load_workbook(one("raw", "*.xlsx"))["vo2 max"]["C2"]
check("odd text", (odd.data_type, odd.value.replace("_x005F_", "_")), ("s", '=1+1 <&> "a", _x0041_'))
check("odd text in CSV", rows(one("raw", "vo2_max.csv"))[1], ["2026-06-01 08:00:00", "51.5", "'=1+1 <&> \x01\"a\", _x0041_"])

# CSV
check("day CSV files", sorted(p.name for p in (folder / "day").glob("*.csv")), ["measures.csv", "workouts.csv"])
check("minute CSV files", sorted(p.name for p in (folder / "minute").glob("*.csv")), ["heart_rate.csv", "step_count.csv"])
check("CSV mark", one("day", "measures.csv").read_bytes()[:3], b"\xef\xbb\xbf")
table = rows(one("day", "measures.csv"))
check("CSV measures", (table[0], table[8]), (measures[0], ["2026-06-08", "8700", "60.5", "45", "157", "71", "7.25", "0.25", "4", "1.5", "1.75"] + [""] * 7))
table = rows(one("day", "workouts.csv"))
check("CSV workouts", (table[0], table[1][:8]), (headers, ["2026-06-01 08:00:00", "2026-06-01 08:30:00", "Course à pied", "Apple\xa0Watch", "0:30:00", "5.4", "0:05:33", ""]))
check("CSV total", sum(float(r[1]) for r in rows(one("minute", "step_count.csv"))[1:]), 12000.0)
check("CSV of an electrocardiogram without a heart rate", [r[2:4] for r in rows(one("raw", "electrocardiogram.csv"))[1:]], [["61", "sinus rhythm"], ["", "inconclusive poor reading"]])
check("CSV raw", rows(one("raw", "step_count.csv"))[1], ["2026-06-01 08:00:00", "2026-06-01 08:10:00", "1000", "Apple\xa0Watch"])

# JSON
data = json.loads(one("day", "*.json").read_bytes())["data"]
metrics = {m["name"]: m for m in data["metrics"]}
check("JSON metrics", list(metrics), ["headache", "heart_rate", "sleep_analysis", "state_of_mind", "step_count", "weight_body_mass"])
check("JSON units", metrics["heart_rate"]["units"], "count/min")
check("JSON entry", metrics["heart_rate"]["data"][1],
      {"date": "2026-06-02 00:00:00 +0200", "end": "2026-06-03 00:00:00 +0200", "qty": 60.5, "Min": 45, "Max": 151, "source": ""})
check("JSON sleep", [(e.get("value"), e["qty"]) for e in metrics["sleep_analysis"]["data"][:5]],
      [(None, 7.25), ("awake", 0.25), ("core", 4), ("deep", 1.5), ("rem", 1.75)])
check("JSON workouts", [w["name"] for w in data["workouts"]], ["Running", "Swimming", "Indoor Cycling", "Strength Training", "Yoga"])
run = data["workouts"][0]
check("JSON run", (run["start"], run["duration"], run["distance"], run["stepCadence"]["qty"], run["maxHeartRate"]["qty"], run["location"]),
      ("2026-06-01 08:00:00 +0200", 1800, {"qty": 5.4, "units": "km"}, 180, 160, "Outdoor"))
check("JSON route", (len(run["route"]), run["route"][0]["latitude"], run["route"][0]["timestamp"]), (1801, 47, "2026-06-01 08:00:00 +0200"))
check("JSON heart", (len(run["heartRateData"]), run["heartRateData"][14]["Avg"], run["heartRateData"][15]["Avg"]), (30, 120, 160))

# Markdown
text = one("day", "*.md").read_text()
check("Markdown title", text.startswith("# Été & santé\n\nPeriod: 2026-06-01 – 2026-06-30\n"), True)
check("Markdown step", "| 2026-06-08 | 8700 |" in text, True)
check("Markdown run", "| Course à pied | Apple\xa0Watch | 0:30:00 | 5.4 | 0:05:33 |" in text, True)
check("Markdown by day", "| 2026-06-01 | 1440 | 89.5 | 50 | 130 |" in one("minute", "*.md").read_text(), True)
for path in folder.glob("*/*.md"):
    lines = path.read_text().splitlines()
    for before, line in zip(lines, lines[1:]):
        if before.startswith("|") and line.startswith("|"):
            check(f"{path.name}: columns", line.count("|") - line.count("\\|"), before.count("|") - before.count("\\|"))

# GPX
check("GPX files", [p.name for p in folder.glob("*/*.gpx")], ["2026-06-01-080000-Running-Apple\xa0Watch.gpx"])
gpx = gpxpy.parse(one("day", "*.gpx").read_text())
points = gpx.tracks[0].segments[0].points
check("GPX track", (gpx.tracks[0].name, gpx.tracks[0].type, len(gpx.tracks[0].segments), len(points)), ("Course à pied", "running", 1, 1801))
check("GPX length", gpx.length_2d(), 5400.0, 10)
check("GPX climb", points[-1].elevation - points[0].elevation, 100.0, 0.1)
check("GPX time", points[60].time.isoformat(), "2026-06-01T06:01:00+00:00")
check("GPX sensors", {e.tag.split("}")[1]: e.text for e in points[1000].extensions[0]}, {"hr": "160", "cad": "90"})

# TCX
T = "{http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2}"
X = "{http://www.garmin.com/xmlschemas/ActivityExtension/v2}"
check("TCX files", len(list((folder / "day").glob("*.tcx"))), 5)


def laps(name):
    return etree.parse(one("day", f"*-{name}-*.tcx")).findall(f".//{T}Lap")


def values(items, tag, kind=float):
    return [kind(x) for item in items for x in [item.findtext(tag)] if x is not None]


lap = laps("Running")
check("TCX run laps", [round(x) for x in values(lap, f"{T}DistanceMeters")], [1000] * 5 + [400])
check("TCX run time", sum(values(lap, f"{T}TotalTimeSeconds")), 1800.0, 0.01)
check("TCX run energy", sum(values(lap, f"{T}Calories", int)), 400)
check("TCX run heart", values(lap, f"{T}AverageHeartRateBpm/{T}Value", int), [120, 120, 132, 160, 160, 160])
check("TCX run extras", (values(lap[:1], f".//{X}LX/{X}AvgRunCadence", int), values(lap[:1], f".//{X}LX/{X}AvgWatts", int)), ([90], [250]))
point = lap[0].findall(f".//{T}Trackpoint")[100]
check("TCX run points", sum(len(x.findall(f".//{T}Trackpoint")) for x in lap), 1801)
check("TCX run point", [point.findtext(f"{T}Time"), point.findtext(f"{T}DistanceMeters"), point.findtext(f"{T}HeartRateBpm/{T}Value"), point.findtext(f".//{X}RunCadence")],
      ["2026-06-01T06:01:40Z", "300", "120", "90"])
lap = laps("Swimming")
check("TCX swim rests", values(lap, f"{T}Intensity", str), ["Resting", "Active", "Resting", "Active", "Resting"])
check("TCX swim metres", values(lap, f"{T}DistanceMeters"), [0, 100, 0, 100, 0])
lap = laps("Indoor Cycling")
check("TCX ride", (sum(values(lap, f"{T}TotalTimeSeconds")), sum(values(lap, f"{T}DistanceMeters")), values(lap[:1], f"{T}Cadence", int)), (3000, 30000, [90]))
check("TCX ride tracks", sum(len(x.findall(f"{T}Track")) for x in lap), len(lap) + 1)
check("TCX empty", len(laps("Yoga")[0].findall(f"{T}Track")), 0)

if len(sys.argv) > 2:
    schemas = Path(sys.argv[2])
    parts = {"gpx": ["http://www.topografix.com/GPX/1/1 gpx.xsd", "http://www.garmin.com/xmlschemas/TrackPointExtension/v1 TrackPointExtensionv1.xsd"],
             "tcx": [f"{T[1:-1]} TrainingCenterDatabasev2.xsd", f"{X[1:-1]} ActivityExtensionv2.xsd"]}
    for kind, files in parts.items():
        imports = "".join('<xs:import namespace="{}" schemaLocation="{}"/>'.format(n, (schemas / f).resolve().as_uri()) for n, f in map(str.split, files))
        schema = etree.XMLSchema(etree.fromstring(f'<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">{imports}</xs:schema>'))
        for path in folder.glob(f"*/*.{kind}"):
            schema.validate(etree.parse(path))
            check(f"{path.name}: schema", [str(e) for e in schema.error_log][:3], [])

print("FAILED" if failures else "all reports are right")
sys.exit(bool(failures))
