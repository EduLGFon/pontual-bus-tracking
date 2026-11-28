# Battery measurement harness

Measurement harness for shared-trip battery drain on Android. It captures
`dumpsys batterystats --charged` over a timed window and parses the dump into a
repeatable report. **This is a measurement harness, not a result.** Do not claim
battery numbers without a real device run.

## Files

- `measure.ts` - Deno CLI parser for a captured batterystats dump.
- `measure.sh` - adb wrapper: reset, wait, capture, parse.
- `measure_test.ts` - tests over synthetic fixtures only.
- `fixtures/` - synthetic batterystats captures for tests. No real device dumps.

## Field-test protocol

Run the same protocol on every measurement you compare. Record all conditions in
the run notes.

| Field         | What to record                                           | Guidance                                                                    |
| ------------- | -------------------------------------------------------- | --------------------------------------------------------------------------- |
| Device        | Model, Android version, battery health/capacity if known | Same device for before/after comparisons.                                   |
| Screen state  | On/off, brightness level, always-on display              | State it explicitly; screen-off and screen-on are different tests.          |
| GPS           | On, mode/accuracy, indoors/outdoors                      | Shared-trip measurements should use the same GPS conditions as the feature. |
| Mobile data   | Carrier, signal strength, Wi-Fi on/off                   | Weak signal increases radio drain; note dead zones.                         |
| Trip duration | Planned and actual duration in minutes                   | Use a fixed window (for example 30 min) for comparable runs.                |
| Repeat count  | Number of runs per condition                             | Run at least 3 times per condition and compare medians, not a single run.   |
| App state     | Package/version, trip active, foreground service active  | Confirm the trip was actually sharing during the window.                    |
| Environment   | Temperature, motion/stationary, route                    | Heat and motion can change GPS/radio behavior.                              |

Suggested procedure:

1. Charge to 100% and unplug, or document the starting charge level.
2. Close unrelated apps and stabilize background activity.
3. Set screen state, brightness, GPS, and mobile data as planned.
4. Reset stats: `adb shell dumpsys batterystats --reset`.
5. Start the shared trip and keep conditions stable for the full duration.
6. Capture: `adb shell dumpsys batterystats --charged > capture.txt`.
7. Parse:
   `cd tools && deno run --allow-read battery/measure.ts --file capture.txt --package com.spotnik.pontual --json`.
8. Repeat at least 3 times and report median/range with the recorded conditions.

## CLI

From `tools/`:

```sh
deno run --allow-read battery/measure.ts --file /path/to/batterystats.txt --package com.spotnik.pontual
deno run --allow-read battery/measure.ts --file /path/to/batterystats.txt --package com.spotnik.pontual --json
```

Wrapper (requires `adb` and `deno`):

```sh
./tools/battery/measure.sh --duration 1800 --package com.spotnik.pontual --output /tmp/pontual-batterystats.txt
```

The wrapper prints manual steps and caveats, resets batterystats, waits for the
requested duration, captures the dump, and runs the parser.

## Output

The parser reports:

- Estimated mAh used by the package (from batterystats estimates).
- Discharge percent over the measured window.
- Duration on battery.
- Estimated mAh/h rate for the package.
- Top wakelocks and top services attributed to the package.

## Caveats

- **No device run, no number.** Synthetic fixtures validate parsing only.
- **Estimates, not ground truth.** `dumpsys batterystats` reports estimated
  power use; hardware meters can differ.
- **Condition-sensitive.** Device model, battery age, signal strength, screen
  state, brightness, GPS quality, temperature, and background apps all affect
  drain.
- **Do not compare unlike runs.** Change one variable at a time and keep the
  protocol fixed.
- **Repeat runs.** Use at least 3 runs per condition; report median and range.
- **No personal data.** Real dumps can contain app identifiers and usage
  details; do not commit them.

## Tests

From `tools/`:

```sh
deno fmt --check
deno lint
deno check battery/measure.ts
deno test --allow-read battery/measure_test.ts
```
