#!/usr/bin/env bash
# Runs the FlowTests of every Flow in delta/package/package.xml against the org that was just
# deployed (alias "target"), then checks element coverage of each non-screen flow.
# Needs the org: run it AFTER a deploy, from the same job. Needs delta/ (run delta.sh first).
#
# The deployment has already succeeded when this runs, so nothing here can undo it.
#   Missing FlowTest or coverage below the minimum: always a warning (a missing FlowTest is already
#   blocked before the merge by the PR check when FLOW_ENFORCE (else QUALITY_ENFORCE) is true).
#   A FlowTest that FAILS: a warning, or an error that turns this step red when ENFORCE=true.
# Env: ENFORCE=true        failing FlowTests turn the step red
#      MIN_FLOW_COVERAGE   minimum element coverage in percent (default 75)
set -uo pipefail
min=${MIN_FLOW_COVERAGE:-75}
enforce=${ENFORCE:-false}
failed=0

summary=${GITHUB_STEP_SUMMARY:-/dev/null}
rows=""
soft() { echo "::warning title=Flow check::$1"; }  # never turns the step red
hard() { # a failing FlowTest: error when enforced, warning otherwise
  if [ "$enforce" = true ]; then echo "::error title=Flow test failed::$1"; failed=1
  else echo "::warning title=Flow test failed::$1 (set FLOW_ENFORCE=true to turn this step red)"; fi
}
row() { rows="$rows| $1 | $2 | $3 |"$'\n'; }  # flow | tests | coverage
tq() { sf data query --use-tooling-api --target-org target --json --query "$1" | jq -c '.result.records'; }

mapfile -t flows < <(python3 - <<'PY'
import xml.etree.ElementTree as ET
ns = "{http://soap.sforce.com/2006/04/metadata}"
for t in ET.parse("delta/package/package.xml").getroot().findall(ns + "types"):
    if t.findtext(ns + "name") == "Flow":
        for m in t.findall(ns + "members"):
            print(m.text)
PY
)
if [ ${#flows[@]} -eq 0 ]; then echo "No Flows in this release. Nothing to test."; exit 0; fi

# 'Flow' in a package.xml can include a wildcard; skip it, the delta never produces one.
for flow in "${flows[@]}"; do
  [ "$flow" = "*" ] && continue
  echo "=== $flow ==="
  file=$(find force-app -name "$flow.flow-meta.xml" -print -quit)
  mapfile -t testfiles < <(grep -rl --include='*.flowtest-meta.xml' "<flowApiName>$flow</flowApiName>" force-app 2>/dev/null)
  if [ ${#testfiles[@]} -eq 0 ]; then soft "$flow has no FlowTest in the repo"; row "$flow" "no FlowTest" "not measured"; continue; fi

  names=""
  for t in "${testfiles[@]}"; do n=$(basename "$t" .flowtest-meta.xml); names="${names:+$names,}'$n'"; done
  in_org=$(tq "SELECT Id FROM FlowTest WHERE DeveloperName IN ($names)" | jq 'length')
  if [ "${in_org:-0}" -eq 0 ]; then soft "$flow: its FlowTests are not in the org"; row "$flow" "not in the org" "not measured"; continue; fi

  # Run asynchronously: a --synchronous run passes but does not record FlowTestCoverage.
  run_id=$(sf flow run test --target-org target --test-level RunSpecifiedTests \
            --class-names "$flow" --code-coverage --json | jq -r '.result.testRunId // empty')
  if [ -z "$run_id" ]; then hard "Could not start the FlowTests for $flow"; row "$flow" "could not start" "not measured"; continue; fi

  status=""
  for _ in $(seq 1 60); do
    status=$(sf data query --target-org target --json \
      --query "SELECT Status FROM ApexTestRunResult WHERE AsyncApexJobId = '$run_id'" | jq -r '.result.records[0].Status // empty')
    case "$status" in Completed|Failed|Aborted) break ;; esac
    sleep 10
  done
  if [ "$status" != "Completed" ]; then hard "FlowTest run $run_id for $flow ended: ${status:-timed out}"; row "$flow" "run ${status:-timed out}" "not measured"; continue; fi

  sf flow get test --target-org target --test-run-id "$run_id" --result-format human
  failing=$(sf flow get test --target-org target --test-run-id "$run_id" --json | jq '.result.summary.failing // 1')
  if [ "$failing" -ne 0 ]; then hard "$flow has $failing failing FlowTest(s)"; tests="❌ $failing failing"; else tests="✅ passed"; fi

  # Coverage. Screen flows are exempt.
  if [ -n "$file" ] && grep -q '<processType>Flow</processType>' "$file"; then echo "Screen flow: coverage not required."; row "$flow" "$tests" "screen flow, not required"; continue; fi
  version_id=$(tq "SELECT Id FROM Flow WHERE Definition.DeveloperName = '$flow' AND Status = 'Active' ORDER BY VersionNumber DESC LIMIT 1" | jq -r '.[0].Id // empty')
  [ -n "$version_id" ] || version_id=$(tq "SELECT Id FROM Flow WHERE Definition.DeveloperName = '$flow' ORDER BY VersionNumber DESC LIMIT 1" | jq -r '.[0].Id // empty')
  if [ -z "$version_id" ]; then soft "$flow: no flow version found in the org to measure coverage"; row "$flow" "$tests" "no version found"; continue; fi

  cov=$(tq "SELECT Id FROM FlowTestCoverage WHERE FlowVersionId = '$version_id'")
  if [ "$(echo "$cov" | jq 'length')" -eq 0 ]; then soft "$flow: 0% coverage, no test covers it"; row "$flow" "$tests" "⚠️ 0%"; continue; fi
  types='["actionCalls","apexPluginCalls","assignments","collectionProcessors","customErrors","decisions","loops","orchestratedStages","recordCreates","recordDeletes","recordLookups","recordRollbacks","recordUpdates","screens","steps","subflows","transforms","waits"]'
  # Elements that only a failure reaches (targets of a fault connector) cannot be covered by a
  # passing test, so they are left out of the count. Everything else is counted.
  elements=$(tq "SELECT Metadata FROM Flow WHERE Id = '$version_id'" | jq -c --argjson t "$types" '
    [.[0].Metadata | to_entries[] | select(.key as $k | $t | index($k)) | .value // [] | .[]] as $all
    | ($all | map(.faultConnector.targetReference // empty)) as $fault
    | [$all[] | .name | select(. as $n | $fault | index($n) | not)] | unique')
  total=$(echo "$elements" | jq 'length')
  ids=$(echo "$cov" | jq -r '[.[].Id | "'"'"'\(.)'"'"'"] | join(",")')
  covered=$(tq "SELECT ElementName FROM FlowElementTestCoverage WHERE FlowTestCoverageId IN ($ids)" \
    | jq --argjson e "$elements" '[.[].ElementName | select(. as $n | $e | index($n))] | unique | length')
  pct=100; [ "$total" -eq 0 ] || pct=$(( covered * 100 / total ))
  if [ "$pct" -lt "$min" ]; then soft "$flow: ${pct}% flow coverage ($covered/$total elements), minimum is ${min}%"; row "$flow" "$tests" "⚠️ ${pct}% ($covered/$total), minimum ${min}%"
  else echo "OK: $flow ${pct}% flow coverage ($covered/$total elements, fault-handler elements not counted)"; row "$flow" "$tests" "✅ ${pct}% ($covered/$total)"; fi
done

{
  echo "### Flow tests and flow coverage"; echo
  echo "The deployment above has already finished. These checks report on the flows it contained and cannot undo it."; echo
  echo "| Flow | FlowTests | Element coverage (fault handlers not counted) |"; echo "|---|---|---|"
  printf '%s' "$rows"; echo
} >> "$summary"

[ "$failed" -eq 0 ] || { echo "Flow checks failed."; exit 1; }
echo "Flow checks finished."
