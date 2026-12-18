"""Fails on a broken analyzer engine always; on High+ findings only when ENFORCE=true."""
import json, os, sys
v = json.load(open(sys.argv[1]))["violations"]
for x in v:
    loc = (x.get("locations") or [{}])[0]
    print(f'{x["severity"]} {x["rule"]} {loc.get("file")}:{loc.get("startLine")}')
if any("EngineError" in x["rule"] for x in v):
    sys.exit("::error::An analyzer engine failed to start. Fix the configuration.")
high = sum(x["severity"] <= 2 for x in v)
if high and os.environ.get("ENFORCE") == "true":
    sys.exit(f"::error::{high} High or Critical findings.")
if high:
    print(f"::warning::{high} High or Critical findings (report-only).")
