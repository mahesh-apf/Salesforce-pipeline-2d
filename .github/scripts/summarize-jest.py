"""Writes the Jest coverage totals and the least-covered LWC files to the job summary."""
import json, os, sys
path = sys.argv[1] if len(sys.argv) > 1 else "coverage/coverage-summary.json"
out = open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/stdout"), "a")
if not os.path.exists(path):
    out.write("### LWC Jest coverage\n\nNo LWC changed in this PR, so Jest did not run and no `jest-coverage` artifact was produced.\n\n")
    sys.exit(0)
d = json.load(open(path))
t = d["total"]
out.write("### LWC Jest coverage\n\n| Lines | Statements | Functions | Branches |\n|---|---|---|---|\n")
out.write("| " + " | ".join(f'{t[k]["pct"]}% ({t[k]["covered"]}/{t[k]["total"]})' for k in ("lines", "statements", "functions", "branches")) + " |\n\n")
files = sorted((v["lines"]["pct"], k) for k, v in d.items() if k != "total")[:10]
if files:
    out.write("Least covered files (lines):\n\n| File | Lines |\n|---|---|\n")
    cwd = os.getcwd() + "/"
    for pct, k in files:
        out.write(f"| `{k.replace(cwd, '')}` | {pct}% |\n")
    out.write("\nThe full HTML report is in the `jest-coverage` artifact of this run (kept 14 days).\n\n")
