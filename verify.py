#!/usr/bin/env python3
"""declared-interval: staleness is judged against the interval the sensor declares in each report: slowing down to save battery is not silence, but three missed intervals are."""
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "tools"))
from appplayer import AppPlayer  # noqa: E402
from mcpclient import Server  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER = os.path.join(HERE, "interval_server")
CAP = os.path.join(HERE, "captures")
SERVER_ID = "com.makemind.sample.declared_interval"
SILENT = "SENSOR SILENT · last value not trusted"


def until(s, test, tries=150):
    for _ in range(tries):
        st = s.call("room.state")
        if test(st):
            return st
        time.sleep(0.1)
    raise AssertionError(st)


# The rule, over MCP.
with Server(["dart", "run", "bin/server.dart"], cwd=SERVER) as s:
    until(s, lambda st: st["status"] == "reporting · every 0.5 s")
    s.call("room.lowbat")
    until(s, lambda st: st["status"] == "reporting slowly · every 3.0 s · battery low")
    time.sleep(7.0)                                                    # two slow gaps of 3 s
    st = s.call("room.state")
    assert st["status"] == "reporting slowly · every 3.0 s · battery low", st   # not silent
    assert not any(l["line"].startswith("SILENT") for l in st["log"]), st["log"]   # not even at the change
    false_alarms = int(st["fixed"].split("silent ")[1].split(" ")[0])
    assert false_alarms >= 2, st
    s.call("room.fail")
    st = until(s, lambda st: st["status"] == SILENT)
    assert st["log"][-1]["line"] == "SILENT · no report for 3 promised intervals (9.0 s)", st

# A promise is believed only up to the room's ceiling: firmware that declares 3600 s and then goes quiet
# is judged at 10 s, shown so, and silent after 30 s, not after three hours.
with Server(["dart", "run", os.path.join(SERVER, "bin", "server.dart")], cwd="/") as s:
    until(s, lambda st: st["status"] == "reporting · every 0.5 s")
    s.call("room.badfw")
    st = until(s, lambda st: st["status"] == "declared interval too long · 3600.0 s, judged at 10.0 s")
    assert st["log"][-1]["line"] == ("sensor says: next reports every 3600.0 s (battery ok) · "
                                     "longer than the 10.0 s this room allows, judged at 10.0 s"), st
    began = time.time()
    st = until(s, lambda st: st["status"] == SILENT, tries=400)
    assert 29 <= time.time() - began <= 33, time.time() - began
    assert st["log"][-1]["line"] == "SILENT · no report for 3 intervals at the room's ceiling (30.0 s)", st

# The same on the screen, which is told at every report.
ap = AppPlayer()
ap.register_server(SERVER_ID, "Declared Interval", server_dir=SERVER)
ap.restart()
ap.open_server(SERVER_ID)
ap.wait_text("CITY MUSEUM · TEXTILE STORE ROOM 2")
ap.wait_text("reporting · every 0.5 s", timeout=20)
ap.tap("Stand-in: battery runs low")
ap.wait_text("reporting slowly · every 3.0 s · battery low", timeout=10)
time.sleep(7.0)
ap.expect_text("reporting slowly · every 3.0 s · battery low")
ap.shot(f"{CAP}/01_slow_is_not_silent.png")
ap.tap("Stand-in: sensor fails")
ap.wait_text(SILENT, timeout=25)                                       # 9 s of silence after the last report, plus the tap and repaint
ap.shot(f"{CAP}/02_three_missed_intervals_is_silent.png")
print(f"declared-interval: at 3 s per report the sensor stayed 'reporting slowly' where a fixed 1.5 s rule cried silent {false_alarms} times; when it stopped, three missed intervals (9 s) made it silent")
