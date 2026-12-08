# Upstream update and release runbook

The command-by-command version of [UPSTREAM.md](UPSTREAM.md) and [BUILD.md](BUILD.md). Run the steps in order; each one says how to know it worked. Replace `OLD` and `NEW` with upstream release tags (for example `12.10.7.0` and `13.2.3.0`), `OLD_BASE` and `NEW_BASE` with their full commit SHAs, and `N` with the new version code.

## Local layout

Keep the checkout next to, never around, the private key:

```text
<parent>/
  repo/              this repository
  signing/           private release key (quietgram-release.p12, signing-password.txt); never inside repo/
  release-X.Y.Z/     downloaded candidate, signed APK, checksum, release notes
```

`scripts/quietgram-sign.py` takes the key directory as an argument, so `../signing` works from `repo/`.

## 1. Choose the upstream release

```sh
git remote add upstream https://github.com/forkgram/TelegramAndroid.git   # once
git fetch upstream --tags
gh release list -R forkgram/TelegramAndroid -L 5
git rev-parse NEW^{commit}          # NEW_BASE: record the full SHA
```

Pick the release marked Latest, never a moving branch head. `OLD_BASE` is the `Base commit` in [UPSTREAM.md](UPSTREAM.md).

Forkgram rewrites its history between releases, so `OLD` is usually not an ancestor of `NEW`. `git log OLD..NEW` is therefore meaningless; compare trees with `git diff OLD NEW`. `git rebase --onto` with exact SHAs still works.

## 2. Rebase the patch stack

```sh
git switch quietgram && git pull --ff-only
bash scripts/quietgram-rebase.sh OLD_BASE NEW_BASE quietgram-update-NEW
```

The helper prints a `git range-diff` at the end; every Quietgram patch should show `=` (unchanged) or a change you can explain. When a conflict stops the rebase:

- **Upstream deleted a file Quietgram patched** (for example a workflow): accept the deletion with `git rm <file>`.
- **Anything else:** keep upstream's code and re-apply the smallest Quietgram change.

Continue without an editor prompt: `GIT_EDITOR=true git rebase --continue`.

## 3. Audit new Search and Archive entry points

```sh
bash scripts/quietgram-audit.sh OLD NEW
```

It prints added upstream lines that open or reveal Archive or global Search, a per-file hit count, new Search/Archive-named files, and inherited workflow jobs that are not restricted to `forkgram/TelegramAndroid` (non-zero exit if any). Read every file in the per-file count. Even with a clean rebase, check:

- **Archive screen:** `DialogsActivity.onFragmentCreate` refuses `folderId == 1`, so any `presentFragment(new DialogsActivity(args))` with `folderId` 1 is already blocked. What is not blocked is UI that *reveals* the Archive row or its preview before navigating. Forkgram 13 added such a gesture (`canFolderPullToArchive`, folder tabs); it is forced to `false`.
- **Archive row:** `getDialogsArray` filters the Archive row out of every list and `hasHiddenArchive()` returns `false`. New code that reads `makeFolderDialogId(1)` directly bypasses both.
- **Main-list search:** `isSupportSearch()` is only true in pick-a-chat mode, and `showSearch(true, …)` and `onSearchExpand` bail out otherwise. New callers of `showSearch(true` or new search fields on the main list need the same guard.
- **Global search in the chat picker:** `getAllowGlobalSearch()` returns `false`.

Known out-of-scope pickers that use `getGlobalSearch()` and are deliberately not patched: `GroupCreateActivity`, `UsersSelectActivity`, `InviteMembersBottomSheet`, `ChatUsersActivity`, `GroupVoipInviteAlert`, `NotificationsCustomSettingsActivity`, `Business/ChatbotsActivity`. `Wallet/WalletSendSelectSender` (added in Forkgram 13) is also unpatched and awaits an owner decision. Report new pickers to the owner rather than silently patching or ignoring them.

Put each fix in its own commit on the candidate branch, named for the upstream feature it neutralizes.

Also compare upstream's manifest and app build changes, since `quietgram/AndroidManifest.xml` only overrides application attributes:

```sh
git diff --stat OLD NEW -- '*AndroidManifest.xml' TMessagesProj_App/build.gradle .github/workflows .gitmodules
```

New submodules often bring their own toolchains (see Pitfalls).

## 4. Bump the version code and provenance

- Write the next number to `quietgram/version-code.txt`. It must be higher than every code in [RELEASES.md](RELEASES.md), including codes that were tagged but never released.
- In [UPSTREAM.md](UPSTREAM.md), update `Stable release`, `Base commit`, `Release` and `Verified`.

Commit both together.

## 5. Build the unsigned candidate in CI

Pushing a candidate branch does not trigger the Quietgram workflows (they run on `quietgram` pushes, pull requests and manual dispatch), so start them explicitly:

```sh
git push origin quietgram-update-NEW
gh workflow run quietgram-java.yml -R Danyalo/Quietgram --ref quietgram-update-NEW
gh workflow run quietgram-apk.yml  -R Danyalo/Quietgram --ref quietgram-update-NEW
gh run list -R Danyalo/Quietgram -w quietgram-apk.yml -L 1          # get the run id
gh run watch RUN_ID -R Danyalo/Quietgram --exit-status --interval 120
```

The Java check takes a few minutes and the APK build about 25–30 minutes. On failure:

```sh
gh run view RUN_ID -R Danyalo/Quietgram --log-failed | grep -iE "error|what went wrong" | head -40
```

## 6. Download, verify and sign

```sh
mkdir -p ../release-NEW
gh run download RUN_ID -R Danyalo/Quietgram -n Quietgram-arm64-unsigned -D ../release-NEW/candidate
cd ../release-NEW
cat candidate/source-commit.txt                    # must equal the candidate branch tip
shasum -a 256 -c candidate/SHA256SUMS
grep -E "^package|application-label:|native-code" candidate/packaging.txt
python3 -I ../repo/scripts/quietgram-sign.py candidate/Quietgram-arm64-unsigned.apk \
  ../signing "$PWD/Quietgram-arm64.apk" --sdk "$ANDROID_HOME"
```

`packaging.txt` must show `io.github.danyalo.quietgram`, the new `versionCode` and `versionName` `NEW-quietgram.N`, label `Quietgram` and `arm64-v8a`. The signer must report certificate SHA-256 `94053625d551a1558bffa4d6e2a104ca9df8d55ba482b15c9fa3c48fc4211989`; a different certificate cannot update existing installs. Never print or commit anything from `signing/`.

## 7. Move the `quietgram` branch

The rebase rewrote history, so this is a force-push. Back up the old tip first, and get the owner's approval before running it.

```sh
git fetch origin
old=$(git rev-parse origin/quietgram)
git push origin "${old}:refs/heads/quietgram-OLD"      # e.g. quietgram-12.10.7
git ls-remote origin quietgram-OLD                       # confirm the backup exists before continuing
git push --force-with-lease="quietgram:${old}" origin quietgram-update-NEW:quietgram
```

Leave `dev` alone unless the owner says otherwise. The push to `quietgram` starts another APK build; it does not need to finish before releasing.

## 8. Tag and publish

```sh
git tag -a quietgram-vNEW-N <candidate tip SHA> -m "Quietgram NEW-quietgram.N (Forkgram NEW)"
git push origin quietgram-vNEW-N
gh release create quietgram-vNEW-N -R Danyalo/Quietgram --verify-tag \
  --title "Quietgram NEW-quietgram.N" --notes-file notes.md \
  Quietgram-arm64.apk Quietgram-arm64.sha256
```

Tags are immutable: never move or delete a published one. Attach exactly one APK so Obtainium's filter selects it. Ask the owner whether to publish as a full release or `--prerelease` (Obtainium skips prereleases) until the phone checks in [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) pass. Then add a row to [RELEASES.md](RELEASES.md).

`notes.md` template:

```markdown
Quietgram based on Forkgram **NEW**: global Search and Archive UI access stay disabled.

- **Version:** `NEW-quietgram.N` (versionCode **N**)
- **Source tag:** `quietgram-vNEW-N` → `<full source SHA>`
- **Upstream base:** [forkgram/TelegramAndroid NEW](https://github.com/forkgram/TelegramAndroid/releases/tag/NEW) → `<NEW_BASE>`
- **APK:** `Quietgram-arm64.apk` (ARM64 only)
- **APK SHA-256:** `<from Quietgram-arm64.sha256>`
- **Signing certificate SHA-256:** `94053625d551a1558bffa4d6e2a104ca9df8d55ba482b15c9fa3c48fc4211989`

### Changes since OLD
- <rebase notes, new entry points neutralized, build fixes>

Unsigned build: CI run [RUN_ID](https://github.com/Danyalo/Quietgram/actions/runs/RUN_ID). Signed locally with the Quietgram release key.
```

## 9. Delete the candidate branch

Once the release is published, the release tag and `quietgram` hold everything on the candidate branch. Check that, then delete it locally and on GitHub:

```sh
git fetch origin
test "$(git rev-parse quietgram-update-NEW)" = "$(git rev-parse quietgram-vNEW-N^{commit})"
git merge-base --is-ancestor quietgram-update-NEW origin/quietgram
git push origin --delete quietgram-update-NEW
git branch -D quietgram-update-NEW
```

Keep the `quietgram-OLD` backup from step 7: it is the only ref holding the old, pre-rebase patch tip. The remaining branches should be `quietgram`, `dev` and one `quietgram-OLD` backup per past update.

## Pitfalls seen in past updates

- **Submodule-pinned toolchains.** Forkgram 13 added `TMessagesProj/jni/wallet-engine`, whose `rust-toolchain.toml` pins Rust 1.96.1; targets added to `stable` are invisible to it, failing with `missing Rust Android targets`. The APK workflow now reads that file. When a native build fails after an update, compare the setup steps in upstream's `.github/workflows/tandroid.yml` with `quietgram-apk.yml`.
- **AGP 9 (Forkgram 13.4).** The old `applicationVariants` API is gone and `resValue` is off by default; `quietgram.gradle` sets the version code in `androidComponents.onVariants` and enables `buildFeatures.resValues`. Upstream's build plugin computes `versionCode * 10 + flavor digit`, which Quietgram's callback overrides; `packaging.txt` must still show the plain code.
- **Maven Central 429s.** `Received status code 429 from server: Too Many Requests` while resolving `build-logic-settings` is rate limiting of the runner, not a build bug; rerun the workflow.
- **zsh variable modifiers.** In zsh, `$old:refs/...` is parsed as `$old` with the `:r` modifier, mangling the refspec. Always write `"${old}:refs/..."`.
- **Stale "pending" runs.** Workflow runs of inherited jobs that are skipped by their repository guard can show as pending or skipped; they are not Quietgram failures.
