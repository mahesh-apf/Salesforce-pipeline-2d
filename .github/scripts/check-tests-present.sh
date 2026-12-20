#!/usr/bin/env bash
# Every changed LWC needs a Jest test and every changed Flow needs a FlowTest file.
# Usage: check-tests-present.sh <from> <to> [lwc|flow|all]   (defaults: HEAD^1 HEAD, the PR merge commit; all)
# Static: reads git and files only, no org. Exits 1 if anything is missing.
set -euo pipefail
from=${1:-HEAD^1}; to=${2:-HEAD}; only=${3:-all}
missing=0
declare -A seen=()
mapfile -d '' changed < <(git diff --name-only -z --diff-filter=ACMRT "$from" "$to" -- force-app)

for f in ${changed[@]+"${changed[@]}"}; do
  if [[ "$only" != flow && "$f" =~ ^(.*/lwc/[^/]+)/ ]]; then
    dir=${BASH_REMATCH[1]}; name=${dir##*/}
    if [[ "$name" == __mocks__ || -n "${seen[$dir]:-}" ]]; then continue; fi
    seen[$dir]=1
    if compgen -G "$dir/__tests__/*.test.js" > /dev/null; then
      echo "OK      LWC $name has a Jest test"
    else
      echo "::error title=Missing Jest test::LWC $name was changed but $dir/__tests__/ has no *.test.js"
      missing=1
    fi
  elif [[ "$only" != lwc && "$f" == *.flow-meta.xml ]]; then
    name=$(basename "$f" .flow-meta.xml)
    if grep -rlq --include='*.flowtest-meta.xml' "<flowApiName>$name</flowApiName>" force-app 2>/dev/null; then
      echo "OK      Flow $name has a FlowTest"
    else
      echo "::error title=Missing FlowTest::Flow $name was changed but no *.flowtest-meta.xml references it"
      missing=1
    fi
  fi
done
[ "$missing" -eq 0 ] || { echo "Add the missing tests, or remove the change."; exit 1; }
echo "Test-presence check passed."
