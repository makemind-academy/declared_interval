# declared-interval

A sensor short of battery reports less often to last longer. A screen with a fixed "no reading for 1.5 s means silent" rule calls it dead every few seconds and trains the staff to ignore the warning. So every report carries the interval the sensor promises until the next, and the server judges silence against that: three missed intervals. A slowed sensor is shown as reporting slowly with a low battery; a sensor that stops altogether is still caught. The screen also counts the false "silent" calls a fixed 1.5 s rule would have made — each time it would have called silence and a report then came. It subscribes to `museum://store-room/2` once and is told at every report.

There is no hardware here: `node/node.c` is a C stand-in battery humidity sensor. The battery and failure buttons stand in for those events and are labelled as such. The screen says so.

| Sensor | Declared interval | Silent after | Shown |
|---|---|---|---|
| battery fine | 0.5 s | 1.5 s | reporting · every 0.5 s |
| battery low | 3.0 s | 9.0 s | reporting slowly · battery low (a fixed 1.5 s rule: silent, wrongly) |
| stopped | — | 9.0 s after the last report | SENSOR SILENT · last value not trusted |

A promise is believed only up to the room's ceiling of 10 s. A sensor whose firmware declares a report every 3600 s and then goes quiet would otherwise be thought alive for three hours; here it is shown as "declared interval too long · 3600.0 s, judged at 10.0 s" and called silent after three intervals at the ceiling, 30 s.

## What is here

- `node/` — the C stand-in.
- `interval_server/` — Dart MCP server (`mcp_server` from pub.dev) that keeps the interval each report declares, calls the sensor silent only after three missed intervals, counts what a fixed rule would have got wrong, publishes the resource and notifies subscribers, and serves the app's page as a `ui://` resource.
- `declared_interval.mbd/` — the app as a folder of JSON. No build step.
- `captures/` — screenshots taken from AppPlayer by `verify.py`.
- `verify.py`, `verify.sh` — the check.

## Open it in AppPlayer

Build the sensor (`cc -O2 -o node node.c` in `node/`), then add a server app with command `dart`, arguments `run <absolute path>/interval_server/bin/server.dart`. The server finds its own files from where it is, so no working folder is needed.

## Verify

```bash
bash verify.sh
```

Over MCP first, then on the screen, following the table above.
