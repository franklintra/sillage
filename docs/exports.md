# The exports

An export holds the measures and the workouts of a period. `ReportWriter` writes every format except PDF, which the app draws.
The same data gives the same bytes: no file holds the date of the export.

| Format | Files |
|---|---|
| Excel | One workbook, `<title> <first day> <last day>.xlsx` |
| CSV | `measures.csv`, or `<measure>.csv` for each one when the steps are shorter than a day, and `workouts.csv` |
| JSON, Markdown | One file, with the same name as the workbook |
| GPX | One file per workout that has a route |
| TCX, FIT | One file per workout |

A file per workout has the name of its FIT file (see `format.md`). When two would have the same name, the second ends with `-2`.
CSV, GPX, TCX and FIT write no file when there is nothing to put in it.

## Tables: Excel, CSV, Markdown

- Texts are in the language of the app. Names of CSV files stay in English.
- Times are local: the time zone of the export for a measure, that of the workout for a workout. Only the JSON has the offset.
- A week, a month or a year has the date of its first day.
- **Days or longer steps**: one table, with a line per step and a column per measure. A reading with extremes has three columns (average, lowest, highest). An event is in hours, with a column for each of its kinds when the steps have kinds.
- **Shorter steps**: one table per measure. A raw reading also has its end and its source, and a raw event its type ("mild", "deep").
- **Summary** (Excel and Markdown): `Count` is the number of values. An amount has a total, a reading has the average of its values. The kinds of an event have a line each, because they overlap ("in bed" and "deep").
- Raw amounts of two devices also have a line each: an iPhone and a Watch count the same steps.
- **Workouts**: the average heart rate and power are those of the FIT file. The speed and the pace count the time without the pauses. The cadence is in steps, turns of the pedals or strokes a minute.

Excel: a sheet stops at 1,048,576 lines, and a longer table goes on in a second sheet.

CSV: RFC 4180, with commas and decimal points, and a UTF-8 mark at the start. A text that starts with `=`, `+`, `-` or `@` gets an apostrophe before it, or a spreadsheet would run it as a formula.

Markdown: a measure with steps shorter than a day and more than 200 values has one line a day, and the file says so.

## JSON

The layout of the daily files (`format.md`), with names and units in English, and `workouts` next to `metrics`.

- A step of more than one reading has the average in `qty`, and its extremes in `Min` and `Max`.
- `source` is empty when the step is not a raw reading. `value` is the kind of an event.
- A workout has the field names of version 2 of Health Auto Export: `id`, `name`, `start`, `end`, `duration` (seconds), `distance`, `avgHeartRate`, `heartRateData` (one line a minute), `route` and so on. `avgPower` and `avgCyclingCadence` are additions. A field without data is not there. The other readings of each second are in the FIT file.

## GPX and TCX

- GPX 1.1, with Garmin's `TrackPointExtension` for the heart rate and the cadence. A pause starts a new segment.
- TCX version 2, with a point a second and the laps of the FIT file. A rest between two laps is a lap of its own, with the intensity `Resting`. Apple Health has the energy of the whole workout only, so each lap gets the part of its time.
- On foot, the cadence is in strides (two steps) a minute, as in Garmin's files.

## PDF

- A4 pages, always light, with text that can be selected and charts that stay sharp.
- The first page has the key numbers. Then each measure has its average, its lowest and highest value, its trend and a chart. A symptom or an alert has the number of days with it.
- The trend compares the second half of the period with the first.
- A list of the workouts follows. With 20 workouts or fewer, each one also has a page with its charts, zones, splits and the line of its route, without a map.
- Unlike the other formats, two PDFs of the same data can differ in a few bytes, because iOS can write the time in them.
