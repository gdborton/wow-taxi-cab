#!/usr/bin/env python3
"""Extract Polestar TravelData flights triples into FlightTimes.lua."""
import os
import re
import sys

src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get("TEMP", "."), "TravelData.lua")
dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
    os.path.dirname(__file__), "..", "FlightTimes.lua"
)

text = open(src, encoding="utf-8").read()
m = re.search(r"flights\s*=\s*\{(.*?)\n\s*\},", text, re.S)
if not m:
    raise SystemExit("flights block not found in " + src)
nums = [int(x) for x in re.findall(r"-?\d+", m.group(1))]
if len(nums) % 3 != 0:
    raise SystemExit("expected triples, got %d numbers" % len(nums))

lines = [
    "local _, Taxi = ...",
    "-- Point-to-point taxi path yards from Polestar TravelData (`travel build`).",
    "-- Upstream: https://github.com/fitzforge/polestar (addon/Polestar/Nav/TravelData.lua)",
    "-- Polestar Forever model: seconds = yards / 30 + 20 boarding overhead per hop",
    "-- (calibrated to in-game boarding→landing recordings; see polestar.guide forge model).",
    "-- Flat triples: fromNodeID, toNodeID, yards.",
    "Taxi.FLIGHT_LEG_YARDS = {",
]
row = []
for i in range(0, len(nums), 3):
    row.append("%d,%d,%d" % (nums[i], nums[i + 1], nums[i + 2]))
    if len(row) >= 8:
        lines.append("  " + ",".join(row) + ",")
        row = []
if row:
    lines.append("  " + ",".join(row) + ",")
lines.append("}")
lines.append("")

dst = os.path.normpath(dst)
open(dst, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
print("legs", len(nums) // 3)
print("wrote", dst)

legs = {(nums[i], nums[i + 1]): nums[i + 2] for i in range(0, len(nums), 3)}
for a, b in ((80, 25), (25, 80), (23, 25), (25, 23), (22, 23), (23, 22)):
    print("%s -> %s: %s yd (~%.0fs air)" % (a, b, legs.get((a, b)), (legs[a, b] / 30.0) if (a, b) in legs else 0))
