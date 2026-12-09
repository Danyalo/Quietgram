# Quietgram agent guide

Quietgram is a personal fork of [Forkgram](https://github.com/forkgram/TelegramAndroid) (itself a Telegram for Android fork) that hides global Search and Archive UI access. Almost all code is upstream; Quietgram is a small patch stack on top of a pinned Forkgram release.

## Where things are

- `quietgram` branch: the patch stack and the branch releases are built from. `dev` is the GitHub default branch but is not updated by the release flow; leave it alone unless told otherwise.
- Quietgram code changes: `TMessagesProj/src/main/java/org/telegram/ui/DialogsActivity.java` and `.../Adapters/DialogsAdapter.java` (Search and Archive), `quietgram.gradle`, `quietgram/` (manifest overrides, `version-code.txt`), the app icon and label resources in `TMessagesProj_App/src/main/res/`.
- CI: `.github/workflows/quietgram-java.yml` (compile check) and `quietgram-apk.yml` (unsigned ARM64 APK). Other workflows are inherited from upstream and must stay restricted to `forkgram/TelegramAndroid`.
- Scripts: `scripts/quietgram-rebase.sh` (replay the patch stack onto a new upstream), `scripts/quietgram-audit.sh` (find new Search/Archive entry points), `scripts/quietgram-release.sh` (verify, sign and draft notes for a CI candidate), `scripts/quietgram-gradle.sh` (CI Gradle with rate-limit retries), `scripts/quietgram-key.py` and `quietgram-sign.py` (local signing).

## Tasks

- **Update to a new upstream release and publish:** follow [docs/quietgram/UPDATE_RUNBOOK.md](docs/quietgram/UPDATE_RUNBOOK.md) step by step.
- **Background:** [UPSTREAM.md](docs/quietgram/UPSTREAM.md) (current base, update policy), [BUILD.md](docs/quietgram/BUILD.md) (packaging and signing), [RELEASES.md](docs/quietgram/RELEASES.md) (version codes used), [RELEASE_CHECKLIST.md](docs/quietgram/RELEASE_CHECKLIST.md) (manual phone checks), [TODO.md](docs/quietgram/TODO.md) (scope).

## Rules

- Never move, delete or reuse a published tag or version code.
- Never commit, print or upload anything from the private `signing/` directory, which lives outside this checkout. Sign APKs locally, not in CI.
- Back up `quietgram` to a branch before any force-push, and confirm force-pushes with the owner.
- Keep Quietgram changes to upstream files minimal and in separate commits per concern; do not merge official Telegram directly.
- Phone checks in RELEASE_CHECKLIST.md are manual; never mark them done from a build or diff alone.
- Individual archived chats opening through links, notifications, forwards or custom folders is an accepted limitation, not a bug.
