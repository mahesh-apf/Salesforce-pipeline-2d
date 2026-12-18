#!/usr/bin/env bash
# Builds delta/ manifests between two commits. Usage: delta.sh <from> <to>
# Profiles and permission sets are included. Paths in .forceignore are excluded.
set -euo pipefail
rm -rf delta && mkdir delta
sf sgd source delta --from "$1" --to "$2" --output-dir delta \
  --ignore-file .forceignore --ignore-destructive-file .forceignore
pkg=delta/package/package.xml
del=delta/destructiveChanges/destructiveChanges.xml
has=false
if grep -q '<types>' "$pkg"; then has=true; fi
if grep -q '<types>' "$del" 2>/dev/null; then has=true; echo "--- DELETIONS ---"; cat "$del"; fi
echo "--- PACKAGE ---"; cat "$pkg"
echo "has_changes=$has" >> "${GITHUB_OUTPUT:-/dev/stdout}"
