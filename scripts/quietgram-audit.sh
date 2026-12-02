#!/usr/bin/env bash
# List upstream changes that may add new global Search or Archive entry points,
# and check that inherited upstream workflows still cannot run in Quietgram.
#
# Forkgram rewrites its history between releases, so OLD is usually not an
# ancestor of NEW. This compares the two trees directly, never `git log OLD..NEW`.
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: bash scripts/quietgram-audit.sh OLD_UPSTREAM NEW_UPSTREAM" >&2
    echo "Pass upstream release tags or full commit SHAs, e.g. 12.10.7.0 13.2.3.0." >&2
    exit 2
fi
old=$(git rev-parse --verify "${1}^{commit}")
new=$(git rev-parse --verify "${2}^{commit}")
src=TMessagesProj/src/main/java

# Each pattern marks code that opens, reveals, or feeds global Search or Archive.
patterns=(
    'putInt\("folderId", ?1\)'          # opens the Archive screen
    'makeFolderDialogId\(1\)'           # looks up the Archive row
    'hasHiddenArchive|archivePull|FolderPull|folderPull|openArchiveOnPull'
    'showSearch\(true'                  # expands the main-list search
    'openSearchField|canToggleSearch'
    'getGlobalSearch\(\)|searchGlobal|contacts\.search|allowGlobalSearch'
)
combined=$(IFS='|'; echo "${patterns[*]}")
hits=$(mktemp)
trap 'rm -f "$hits"' EXIT

echo "== Added upstream lines touching Search/Archive entry points ($1 -> $2)"
# -U0 diff; awk prefixes each added line with path:line so grep can filter it.
git diff -U0 "$old" "$new" -- "$src" | awk '
    /^\+\+\+ / { path = substr($0, 7); next }
    /^@@ / { split($3, a, ","); line = substr(a[1], 2) + 0; next }
    /^\+/ { print path ":" line ": " substr($0, 2); line++ }
' | grep -E "$combined" | sed -E 's/[[:space:]]+/ /g' | cut -c1-220 > "$hits" || true
if [[ -s "$hits" ]]; then
    cat "$hits"
    echo
    echo "-- Hits per file (review every file listed here)"
    cut -d: -f1 "$hits" | sort | uniq -c | sort -rn
else
    echo "(none)"
fi

echo
echo "== New upstream files whose names mention Search, Archive, or Dialogs"
git diff --diff-filter=A --name-only "$old" "$new" -- "$src" | grep -iE 'search|archive|dialogs' || echo "(none)"

echo
echo "== Inherited workflows without a forkgram/TelegramAndroid guard (checked in the working tree)"
unguarded=0
for wf in .github/workflows/*.yml; do
    [[ $(basename "$wf") == quietgram-* ]] && continue
    # Report every job whose body has no `if:` restricting it to the upstream repository.
    result=$(awk '
        /^jobs:/ { injobs = 1; next }
        injobs && /^[^ #]/ { injobs = 0 }
        injobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ {
            if (job != "" && !guarded) print job
            job = $1; sub(":", "", job); guarded = 0; next
        }
        # A job-level `if:` may continue on more-indented lines (`if: >-`).
        injobs && /^    if:/ { inif = 1; if (/forkgram\/TelegramAndroid/) guarded = 1; next }
        injobs && inif && /^      / { if (/forkgram\/TelegramAndroid/) guarded = 1; next }
        { inif = 0 }
        END { if (job != "" && !guarded) print job }
    ' "$wf")
    for job in $result; do
        echo "$wf: job '$job' is not restricted to forkgram/TelegramAndroid"
        unguarded=1
    done
done
[[ $unguarded == 0 ]] && echo "(all guarded)"

echo
echo "Review each hit by hand: see docs/quietgram/UPDATE_RUNBOOK.md for known out-of-scope pickers."
exit "$unguarded"
