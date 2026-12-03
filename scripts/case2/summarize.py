"""Summarize real HTTP points in comparable windows under the same WireMock fault."""
import datetime
import json
from pathlib import Path
import re
import sys

base = Path(sys.argv[1])
load = json.loads((base / "k6-summary.json").read_text())
fault = json.loads((base / "fault.json").read_text())
change = json.loads((base / "change-timing.json").read_text())
end = max(json.loads((base / (name + "-end.json")).read_text()) for name in ["changed-a", "changed-b"])
points = []
for line in (base / "k6-points.ndjson").read_text().splitlines():
    point = json.loads(line)
    if point["metric"] == "http_req_duration":
        data = point["data"]
        whole, _, fraction = data["time"].removesuffix("Z").partition(".")
        finish = datetime.datetime.fromisoformat(whole).replace(tzinfo=datetime.timezone.utc).timestamp()
        finish += float("0." + fraction) if fraction else 0
        points.append({"start": finish - data["value"] / 1000, "ms": data["value"],
                       "status": data["tags"].get("status")})

def window(begin, stop):
    durations = sorted(p["ms"] for p in points if begin <= p["start"] < stop and p["status"] == "202")
    assert durations, "Missing UNKNOWN traffic in a required fault window"
    rank = (len(durations) - 1) * .95
    lower = int(rank)
    upper = min(lower + 1, len(durations) - 1)
    p95 = durations[lower] + (durations[upper] - durations[lower]) * (rank - lower)
    return {"beginEpoch": begin, "endEpoch": stop, "unknownSamples": len(durations), "p95Ms": p95}

inflight = {}
for file in base.glob("*.prom"):
    values = re.findall(r"^demo_status_inflight(?:\{[^}]*\})? ([0-9.eE+-]+)$", file.read_text(), re.M)
    if values:
        inflight[file.name] = float(values[0])
assert max(inflight.values()) > 0, "No actual in-flight samples"
result = {
    "offeredRps": json.loads((base / "k6-profile.json").read_text())["rate"],
    "achievedRps": load["metrics"]["http_reqs"]["values"]["count"] / (load["state"]["testRunDurationMs"] / 1000),
    "wholeRunP95Ms": load["metrics"]["http_req_duration"]["values"]["p(95)"],
    "before": window(fault["observedAt"] - fault["directSeconds"], change["t0"]),
    "after": window(change["t3"], end),
    "inflightSnapshots": inflight,
    "note": "Request starts estimated from k6 completion time and duration. Fault unchanged in both windows."
}
(base / "windows.json").write_text(json.dumps(result, indent=2))
