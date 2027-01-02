# The files

These are the files of the sync. Those that a person makes in the Export tab are in [exports.md](exports.md).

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
- An event (sleep, symptom) has `date`, `end`, `qty` in hours and `value`. For sleep, `value` is `in_bed`, `asleep`, `awake`, `core`, `deep` or `rem`. For the others, it is the number of HealthKit. An event that still goes on, like a pregnancy, has no `end` and no `qty`.
- The cycle has one event for each kind of entry: `menstrual_flow`, `intermenstrual_bleeding`, `cervical_mucus_quality`, `ovulation_test_result`, `contraceptive`, `pregnancy`, `lactation` and others. In `menstrual_flow`, `cycle_start` is true on the first day of a cycle.
- `state_of_mind` has `qty`, the valence from -1 (very unpleasant) to 1 (very pleasant), `value`, which is `momentary_emotion` or `daily_mood`, and the lists `labels` and `associations`, in English.
- `electrocardiogram` has `qty`, the average heart rate (absent when the Watch gave none), and `value`, the classification: `sinus_rhythm`, `atrial_fibrillation`, `inconclusive_low_heart_rate`, `inconclusive_high_heart_rate`, `inconclusive_poor_reading`, `inconclusive_other`, `not_set` or `unrecognized`. The curve is in a file of its own.
- Medications are not in the files. iOS has a separate permission sheet for them, and it shows that sheet at each request, also to a person who takes none.
- Percentages go from 0 to 100.
- A measure with no data that day is not in the file, and a day with no data has no file.

## Electrocardiograms: JSON

Each one is a file, `ECG/<local date>-<local time>.json`:

```json
{"average_heart_rate": 61, "classification": "sinus_rhythm", "date": "2026-06-01 09:00:00 +0200", "end": "2026-06-01 09:00:30 +0200",
 "sampling_frequency": 512, "source": "Apple Watch", "symptoms": "none", "units": "µV", "voltages": [12.5, 13.1, null]}
```

- `voltages` has one value every 1 / `sampling_frequency` seconds from `date`, for a lead similar to lead I. `null` is a value that the Watch did not give.
- `symptoms` is `none`, `present` or `not_set`.
- `average_heart_rate` and `sampling_frequency` are absent when Apple Health has none.

## On the iPhone

The files go to the folder Sillage of iCloud Drive, which belongs to the app, or to the folder that you chose. In iCloud Drive, the app removes its copy on the phone as soon as iCloud has the file. Without iCloud and without a chosen folder, the files wait in the app. They move out as soon as there is a folder, and the app keeps nothing.

## When files change

- A workout is written again for a day after its end, because the Watch sends the route and the last readings later.
- Each run writes the last 3 days again, and once a day the last 14.
- When you delete a workout in Apple Health, Sillage deletes its file. The file of an electrocardiogram stays.
- When an update adds kinds of data, the app asks for them once and adds them to the files of the past days. Nothing else in these files changes, also when the time zone or the chosen measures are not the same any more. A day that has none of them keeps the same file.
