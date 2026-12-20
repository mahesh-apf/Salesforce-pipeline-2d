#!/usr/bin/env bash
# Appends a results table to the job summary.
# Usage: step-summary.sh "<title>" "<check>|<outcome>|<blocks>" ...
#   outcome = the step's `outcome` (success, failure, skipped, cancelled)
#   blocks  = true when a failure of that check blocks the PR, false when it is report-only
set -uo pipefail
out=${GITHUB_STEP_SUMMARY:-/dev/stdout}
title=$1; shift
{
  echo "### $title"; echo
  echo "| Check | Result |"; echo "|---|---|"
  for row in "$@"; do
    IFS='|' read -r name outcome blocks <<< "$row"
    case "$outcome" in
      success) r="✅ Passed" ;;
      skipped) r="⏭️ Not run" ;;
      cancelled) r="⏹️ Cancelled" ;;
      failure) if [ "$blocks" = true ]; then r="❌ Failed, blocks the PR"; else r="⚠️ Findings, report-only (not blocking)"; fi ;;
      *) r="$outcome" ;;
    esac
    echo "| $name | $r |"
  done
  echo
} >> "$out"
