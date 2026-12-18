#!/usr/bin/env bash
# Runs "sf project deploy <verb>" on the delta. Usage: deploy.sh <start|validate> [extra flags]
set -euo pipefail
verb=$1; shift
args=(project deploy "$verb" --manifest delta/package/package.xml --target-org target
      --test-level "${TEST_LEVEL:-RunLocalTests}" --wait 120 "$@")
if grep -q '<types>' delta/destructiveChanges/destructiveChanges.xml 2>/dev/null; then
  args+=(--post-destructive-changes delta/destructiveChanges/destructiveChanges.xml)
fi
sf "${args[@]}"
