# Quietgram APK builds

The supported phone target is ARM64 (`afatFd_v8aRelease`). Packaging overrides live in `quietgram.gradle` and `quietgram/AndroidManifest.xml`; the upstream app build file has one extra apply statement. The launcher label is Quietgram, its default icon is a green conversation bubble, and it uses a distinct application ID. Source namespaces remain unchanged.

The release manifest retains the upstream SDK23 overlay's capabilities. When updating upstream, compare that overlay with `quietgram/AndroidManifest.xml` as well as reviewing the two UI patches.

The OS-facing app label is a Gradle-generated `quietgram_app_name` resource. Keep it out of the source `values/strings.xml`: upstream's asset localization generator force-discards most source string resources from release APKs, so adding the label there would remove a manifest dependency during shrinking.

## Candidate pipeline

`.github/workflows/quietgram-apk.yml` runs only on pushes to this repository's `quietgram` branch or a manual dispatch. It has read-only repository permissions and does not run on external pull requests. It fetches pinned submodules, builds native dependencies from source, then assembles an unsigned APK. The workflow uses JDK 21, SDK 36, Build Tools 36.0.0, NDK 27.2.12479018 and CMake 3.22.1. Other native host tools and the Rust stable toolchain currently come from the runner (wallet-engine additionally installs the Rust version pinned in its `rust-toolchain.toml`); byte-for-byte reproducibility is not yet claimed.

`APP_ID` and `APP_HASH` are read from repository Actions secrets. Values are validated without printing them and passed as command-line project properties, so upstream's zero placeholders cannot override them. CI does not modify committed credentials. The candidate artifact includes the unsigned APK, its checksum, packaging information, and source commit. It is retained for 14 days and is not an installable phone release.

`CHECK_UPDATES=0` keeps Forkgram's update mechanism off; Obtainium will handle published GitHub Releases.

## Versioning and signing

The release version code lives in `quietgram/version-code.txt`; Gradle and the APK workflow both read it, so bumping a release is a one-line commit. `-PQUIETGRAM_VERSION_CODE=N` still overrides it for local experiments. This is the final Android versionCode without upstream's ABI multipliers. Increase this value for every published APK, including rebuilds of the same upstream version. Its versionName combines the upstream version with `-quietgram.N`. Record published codes in release notes; do not derive them solely from a workflow run number.

Unsigned builds are the default. The public upstream test signing key is explicitly removed from Quietgram's release configuration. A real signed build must supply `RELEASE_KEYSTORE_FILE`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_PASSWORD`, and `RELEASE_KEY_ALIAS` as Gradle project properties. The private signing key must remain consistent across phone updates and must have a secure backup before the first release.

Alternatively, build the candidate in CI and sign it locally. This keeps the release key off GitHub:

```sh
python3 scripts/quietgram-key.py /absolute/private/new-key-directory
python3 scripts/quietgram-sign.py candidate/Quietgram-arm64-unsigned.apk \
  /absolute/private/new-key-directory /absolute/output/Quietgram-arm64.apk \
  --sdk /absolute/android/sdk
```

Run key creation once. It creates an encrypted PKCS12 keystore with a random password, restricts directory/file permissions, and writes a public certificate fingerprint. The password file is plain text; save it and the keystore in a password vault or encrypted backup. Key creation refuses an existing directory and refuses writing inside the source checkout. Signing refuses an existing output and an already signed input, aligns the APK for 16 KB native pages, verifies the signature and saved certificate fingerprint, and writes an APK checksum and verification report. Never publish the private key directory.

Initial release certificate SHA-256 (public): `94053625d551a1558bffa4d6e2a104ca9df8d55ba482b15c9fa3c48fc4211989`.

## Local packaging check

This checks the manifest and resources without compiling native dependencies or using API secrets:

```sh
./gradlew --no-daemon \
  :TMessagesProj_App:processAfatFd_v8aReleaseManifest \
  :TMessagesProj_App:processAfatFd_v8aReleaseResources \
  -Parm64-v8a -x buildNativeDeps
```

A full APK additionally requires all native submodules and the host tools listed in upstream BUILDING.md. CI deliberately builds only ARM64 with `ABIS=arm64-v8a`, then disables the redundant Gradle `buildNativeDeps` task after prebuilding the required libraries.
