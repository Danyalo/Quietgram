#!/usr/bin/env bash
# Run ./gradlew with the given arguments, retrying when Maven Central or the Gradle Plugin Portal rate-limits the
# runner (HTTP 429). Any other failure exits at once with Gradle's status.
#
#   scripts/quietgram-gradle.sh --no-daemon :TMessagesProj:compileReleaseJavaWithJavac -x buildNativeDeps

set -uo pipefail

attempts=${QUIETGRAM_GRADLE_ATTEMPTS:-4}
log=$(mktemp)
trap 'rm -f "$log"' EXIT

for attempt in $(seq 1 "$attempts"); do
  ./gradlew "$@" 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  if [ "$status" -eq 0 ]; then
    exit 0
  fi
  if ! grep -q 'status code 429' "$log" || [ "$attempt" -eq "$attempts" ]; then
    exit "$status"
  fi
  delay=$((attempt * 90))
  echo "::warning::Gradle hit HTTP 429 (rate limited); retrying in ${delay}s (attempt $((attempt + 1)) of $attempts)"
  sleep "$delay"
done
