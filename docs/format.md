# The files

## Workouts: FIT

The name is `<local date>-<local time>-<sport>-<source>.fit`. The source is the name of the app or device in Apple Health, with spaces in place of hyphens.

| Message | Content |
|---|---|
| `record` | One a second, where at least one sensor has a reading. None during a pause. |
| `length` | Pool swims: each length with its stroke and stroke count. A gap of 10 s or more after a length is an `idle` length. |
| `lap` | The laps of the recording app. Without any: one lap per kilometre on foot, one per 5 km by bike. In the water and on skis, the segments of the Watch. |
| `session` | The totals. `total_calories` is the active energy only. The average speed and cadence count the stops. |

Cadence on foot is in strides (two steps) a minute, as FIT wants it.

The session has developer fields, with the names that HealthFit uses where it has the same data: `SESSION UUID` (the identifier of the workout in Apple Health), `SESSION INDOOR`, `SESSION ACTIVITY TYPE` (the number of `HKWorkoutActivityType`), `SESSION WEATHER HUMIDITY` (percent × 100), `AVG METs` (× 100) and `RESTING ENERGY` (kcal).

## Measures: JSON

```json
{"data": {"metrics": [
  {"name": "vo2_max", "units": "ml/(kg·min)", "data": [
    {"date": "2026-06-01 09:00:00 +0200", "qty": 51.5, "source": "Apple Watch"}]}]}}
```

- A day is a local day, in the time zone of the phone when the file is written.
- An amount (steps, distance, energy, food) has one line per minute. The lines of a day add up to the total that Apple Health shows, so two devices do not count twice. `source` then names every device, separated by `|`.
- A reading (heart rate, VO2 max, weight) has one line per sample.
- An event (sleep, symptom) has `date`, `end`, `qty` in hours and `value`. For sleep, `value` is `in_bed`, `asleep`, `awake`, `core`, `deep` or `rem`. For the others, it is the number of HealthKit.
- Percentages go from 0 to 100.
- A measure with no data that day is not in the file, and a day with no data has no file.

## On the iPhone

In a folder of iCloud Drive, the app removes its copy on the phone as soon as iCloud has the file. What the app wrote before a folder was chosen moves there, and the app keeps nothing.

## When files change

- A workout is written again for a day after its end, because the Watch sends the route and the last readings later.
- Each run writes the last 3 days again, and once a day the last 14.
- When you delete a workout in Apple Health, Sillage deletes its file.
