"""Fails on a broken analyzer engine always; on High+ findings only when ENFORCE=true."""
import collections, json, os, sys
v = json.load(open(sys.argv[1]))["violations"]
names = {1: "Critical", 2: "High", 3: "Moderate", 4: "Low", 5: "Info"}
with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/stdout"), "a") as out:
    out.write("### Salesforce Code Analyzer\n\n")
    if not v:
        out.write("No findings.\n\n")
    else:
        c = collections.Counter(x["severity"] for x in v)
        out.write("| Severity | Findings |\n|---|---|\n")
        for sev in sorted(c):
            out.write(f"| {names.get(sev, sev)} | {c[sev]} |\n")
        out.write("\n| Severity | Rule | Location |\n|---|---|---|\n")
        for x in sorted(v, key=lambda x: x["severity"])[:20]:
            loc = (x.get("locations") or [{}])[0]
            out.write(f'| {names.get(x["severity"], x["severity"])} | {x["rule"]} | `{loc.get("file", "").split("force-app/")[-1]}:{loc.get("startLine")}` |\n')
        if len(v) > 20:
            out.write(f"\n{len(v) - 20} more in the `code-analyzer-report` artifact (kept 14 days).\n")
        out.write("\n")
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
