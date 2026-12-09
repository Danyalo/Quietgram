#!/usr/bin/env bash
# Runbook step 6 in one command: download a passing quietgram-apk.yml run, verify it against the checked-out
# candidate, sign it with ../signing, and draft notes.md. It publishes nothing: it ends by printing the commands for
# steps 7-9 (force-push, tag, release, ledger, cleanup), filled in for this release.
#
#   scripts/quietgram-release.sh RUN_ID OLD     (run from the candidate branch; OLD is the previous upstream tag)
#
# Output goes to ../release-VERSION/ next to the checkout (VERSION = APP_VERSION_NAME, e.g. 13.4.7).

set -Eeuo pipefail

if [ $# -ne 2 ]; then
  echo "usage: $0 RUN_ID OLD_UPSTREAM_TAG" >&2
  exit 2
fi
run_id=$1 old=$2
gh_repo=Danyalo/Quietgram
certificate=94053625d551a1558bffa4d6e2a104ca9df8d55ba482b15c9fa3c48fc4211989

die() { echo "error: $*" >&2; exit 1; }

repo=$(git rev-parse --show-toplevel)
parent=$(dirname "$repo")
cd "$repo"
: "${ANDROID_HOME:?set ANDROID_HOME to the Android SDK}"
[ -z "$(git status --porcelain)" ] || die "working tree is not clean"

code=$(tr -d '[:space:]' < quietgram/version-code.txt)
version=$(sed -n 's/^APP_VERSION_NAME=//p' gradle.properties)
new=$(sed -n 's/^- Stable release: `\(.*\)`$/\1/p' docs/quietgram/UPSTREAM.md)
new_base=$(sed -n 's/^- Base commit: `\(.*\)`$/\1/p' docs/quietgram/UPSTREAM.md)
branch=$(git branch --show-current)
head=$(git rev-parse HEAD)
tag="quietgram-v${version}-${code}"
name="${version}-quietgram.${code}"
[ -n "$branch" ] || die "check out the candidate branch first"
[ -n "$code" ] && [ -n "$version" ] && [ -n "$new" ] && [ -n "$new_base" ] || die "could not read version or upstream base"
[ "$(git rev-parse "${new}^{commit}")" = "$new_base" ] || die "UPSTREAM.md base commit is not tag $new"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && die "tag $tag already exists"

run_json=$(gh run view "$run_id" -R "$gh_repo" --json conclusion,headSha,workflowName)
[ "$(jq -r .workflowName <<<"$run_json")" = "Quietgram APK candidate" ] || die "run $run_id is not the APK workflow"
[ "$(jq -r .conclusion <<<"$run_json")" = success ] || die "run $run_id did not succeed"
[ "$(jq -r .headSha <<<"$run_json")" = "$head" ] || die "run $run_id built $(jq -r .headSha <<<"$run_json"), not HEAD $head"

out="$parent/release-$version"
[ ! -e "$out/candidate" ] || die "$out/candidate already exists; move it aside to start over"
mkdir -p "$out"
gh run download "$run_id" -R "$gh_repo" -n Quietgram-arm64-unsigned -D "$out/candidate"

cd "$out"
[ "$(tr -d '[:space:]' < candidate/source-commit.txt)" = "$head" ] || die "candidate source-commit.txt is not HEAD"
shasum -a 256 -c candidate/SHA256SUMS
for required in "package: name='io.github.danyalo.quietgram' versionCode='$code' versionName='$name'" \
    "application-label:'Quietgram'" "native-code: 'arm64-v8a'"; do
  grep -qF "$required" candidate/packaging.txt || die "packaging.txt lacks: $required"
done

sign_log=$(python3 -I "$repo/scripts/quietgram-sign.py" candidate/Quietgram-arm64-unsigned.apk "$parent/signing" \
  "$out/Quietgram-arm64.apk" --sdk "$ANDROID_HOME")
grep -qF "Public certificate SHA-256: $certificate" <<<"$sign_log" || die "APK was not signed with the Quietgram release certificate"
apk_sha=$(cut -d' ' -f1 Quietgram-arm64.sha256)

cat > notes.md <<EOF
Quietgram based on Forkgram **$new**: global Search and Archive UI access stay disabled.

- **Version:** \`$name\` (versionCode **$code**)
- **Source tag:** \`$tag\` → \`$head\`
- **Upstream base:** [forkgram/TelegramAndroid $new](https://github.com/forkgram/TelegramAndroid/releases/tag/$new) → \`$new_base\`
- **APK:** \`Quietgram-arm64.apk\` (ARM64 only)
- **APK SHA-256:** \`$apk_sha\`
- **Signing certificate SHA-256:** \`$certificate\`

### Changes since $old
- TODO

Unsigned build: CI run [$run_id](https://github.com/$gh_repo/actions/runs/$run_id). Signed locally with the Quietgram release key.
EOF

old_version=${old%.0}
cat <<EOF

Verified and signed: $out/Quietgram-arm64.apk (SHA-256 $apk_sha)
Drafted: $out/notes.md — replace the TODO under "Changes since $old" before publishing.

Remaining steps (7-9 of docs/quietgram/UPDATE_RUNBOOK.md), from $repo:

  git fetch origin
  old=\$(git rev-parse origin/quietgram)
  git push origin "\${old}:refs/heads/quietgram-$old_version"
  git ls-remote origin quietgram-$old_version
  git push --force-with-lease="quietgram:\${old}" origin $branch:quietgram

  ! grep -q TODO $out/notes.md
  git tag -a $tag $head -m "Quietgram $name (Forkgram $new)"
  git push origin $tag
  gh release create $tag -R $gh_repo --verify-tag --title "Quietgram $name" \\
    --notes-file $out/notes.md $out/Quietgram-arm64.apk $out/Quietgram-arm64.sha256

RELEASES.md row (and add quietgram-$old_version to the backup branch list):
| $code | \`$name\` | \`$tag\` (\`${head:0:10}\`) | Forkgram $new (\`${new_base:0:10}\`) | [$tag](https://github.com/$gh_repo/releases/tag/$tag) |

Then delete the candidate branch (step 9) with $branch.
EOF
