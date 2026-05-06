<p align="center"><img src="assets/negative-mark.svg" alt="Negative" width="72" height="72"></p>

# Resonance

**Deliberate, on-demand HTTP(S) measurements on Android and iOS, with real sockets and typed failures.**

**English** | [العربية](README.ar.md)

[![Kotlin](https://img.shields.io/badge/KOTLIN-7f52ff?style=for-the-badge&logo=kotlin&logoColor=white&labelColor=1b1f27)](https://kotlinlang.org/)
[![Android](https://img.shields.io/badge/ANDROID-API%2026%2B-3ddc84?style=for-the-badge&logo=android&logoColor=0b0d10&labelColor=1b1f27)](https://developer.android.com/)
[![Swift](https://img.shields.io/badge/SWIFT-5-F05138?style=for-the-badge&logo=swift&logoColor=white&labelColor=1b1f27)](https://swift.org/)
[![iOS](https://img.shields.io/badge/iOS-17%2B-000000?style=for-the-badge&logo=apple&logoColor=white&labelColor=1b1f27)](https://developer.apple.com/ios/)
[![CI](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml/badge.svg)](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml)
[![iOS CI](https://github.com/Sifr-Dev/Resonance/actions/workflows/ios.yml/badge.svg)](https://github.com/Sifr-Dev/Resonance/actions/workflows/ios.yml)
[![License: MIT](https://img.shields.io/badge/LICENSE-MIT-2ea043?style=for-the-badge&labelColor=1b1f27)](LICENSE)

Resonance owns its identity end to end: the Gradle project, Android
application ID, Kotlin namespace, Room database, DataStore file, Swift package,
iOS bundle identifier, export format and CI artifacts are all named `Resonance`
/ `io.resonance.observability`. There are no legacy `pulse` aliases, packages or
identifiers left in the tree.

## What it is

Resonance is an Android and iOS app for measuring one HTTP or HTTPS request at a time.
It resolves the host through the platform resolver, opens a real TCP socket,
performs verified TLS when the scheme requires it, reads a bounded response, and
shows DNS, TCP, TLS, header and body timings separately. Measurements happen
only after a user action; there is no polling, analytics or background monitor.

## Current capabilities

- **Real DNS, TCP, TLS and HTTP measurement** with SNI, hostname verification
  and platform trust. Proof: `app/src/main/java/io/resonance/observability/probe/
  AndroidNetworkProbe.kt`, `.../probe/NetworkProbe.kt`,
  `app/src/test/.../probe/LocalTlsFixtureTest.kt`.
- **Typed failure boundaries** for DNS, connect, certificate, protocol,
  timeout and body-limit failures; HTTP 4xx/5xx is a completed measurement.
  Proof: `NetworkProbe.kt`;
  `app/src/test/.../probe/LocalHttpFixtureTest.kt`.
- **Bounded body reads** with a 64 KiB cap and no payload persistence.
  Proof: `NetworkProbe.readBody`;
  `LocalHttpFixtureTest` (`declared oversized body fails before reading body`,
  `chunked body larger than limit fails`).
- **Interim 1xx handling**: `100 Continue` and `103 Early Hints` are consumed
  until the final status, counted, and included in header timing; `101` and
  unbounded interim responses are typed protocol failures.
  Proof: `app/src/test/.../probe/InterimResponseTest.kt` (8 cases).
- **Redirect classification without following**: the first `Location` is
  reduced to `scheme://authority` and classified as same-origin, cross-origin,
  upgrade, downgrade or unresolved, so credentials and paths are not stored.
  Proof: `.../probe/RedirectClassifier.kt`,
  `app/src/test/.../probe/RedirectBoundaryTest.kt`.
- **Cancellation of an active attempt** without storing it.
  Proof: `NetworkProbe.closeActiveSocket`;
  `LocalHttpFixtureTest` (`cancelled blocked body is not converted to failure`).
- **Local history and export**: Room retains up to 2,000 attempts; versioned
  JSONL and CSV export goes through the Android document picker.
  Proof: `.../data/MeasurementDao.kt`, `.../data/HistoryRepository.kt`,
  `.../export/MeasurementExporter.kt`,
  `app/src/test/.../export/MeasurementExporterTest.kt`.
- **No backup of measurements or settings**; backups exclude both stores.
  Proof: `app/src/main/res/xml/backup_rules.xml`,
  `app/src/main/res/xml/data_extraction_rules.xml`.

## Quick start

Requirements: JDK 17 as the declared compatibility baseline, Android SDK
platform 36 and Build Tools 36. Set `ANDROID_HOME` / `ANDROID_SDK_ROOT` or use
`local.properties`. The repository wrapper supplies Gradle.

```sh
git clone https://github.com/Sifr-Dev/Resonance.git
cd Resonance
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug --max-workers=2
# With a booted API 26+ emulator or device:
./gradlew :app:connectedDebugAndroidTest --max-workers=2
```

The debug APK is written to `app/build/outputs/apk/debug/app-debug.apk`. No
release signing credentials are committed; without `keystore.properties` the
release build produces an unsigned artifact.

## Verification

Executed on 2025-01-06 on Linux x86-64 with the repository Gradle wrapper and
Android SDK 36:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

Observed: `BUILD SUCCESSFUL`; **47 unit tests, 0 failures, 0 errors, 0
skipped**; `lintDebug` passed; `app-debug.apk` assembled.

**How tests are counted.** The headline figure is JVM unit tests from
`app/src/test` — one per `@Test` method, all reported individually by the
Gradle test task. The 21 instrumented tests under `app/src/androidTest` are
counted separately because they need a device or emulator; together the two
source sets hold 68 `@Test` methods.

Instrumented tests were **not** run on that workstation (no booted emulator was
used). They do run in CI: workflow run
[46269556080](https://github.com/Sifr-Dev/Resonance/actions/runs/46269556080) on
commit `07d72d5` passed both jobs — JVM unit tests, `lintDebug` and
`assembleDebug` in one, and `connectedDebugAndroidTest` on an API 36 emulator in
the other — and uploaded the `resonance-debug-apk` artifact. The repository also
records a previous local API 36 emulator run in
[docs/VERIFICATION.md](docs/VERIFICATION.md).

## Architecture

```text
app/src/main/java/io/resonance/observability
  probe/NetworkProbe.kt          staged DNS/TCP/TLS/HTTP measurement engine
  probe/AndroidNetworkProbe.kt   platform resolver, sockets and trust wiring
  probe/RedirectClassifier.kt    redirect boundary reduction
  probe/Measurement.kt           result model and typed outcomes
  data/                          Room database, DAO, history and settings
  export/MeasurementExporter.kt  versioned JSONL and CSV export
  ui/                            Compose screen and view model
app/src/test                     JVM unit and loopback fixture tests
app/src/androidTest              Room, TLS, probe and Compose device tests
docs/                            architecture, verification and engineering log
ios/                              Swift package, SwiftUI app, Xcode project and tests
```

## Native iOS app

`ios/` contains a native SwiftUI app with the same measurement contract:
Swift Package modules for domain, data and theme, a real POSIX TCP transport,
Apple SecureTransport TLS with platform trust and hostname verification, bounded
history in a local JSON store, and JSONL/CSV export through the system document
picker. There are no sample measurements: the empty, running, failure and
success states are all driven by the live engine.

```sh
# Portable core/data tests on Linux (57 tests; no Apple frameworks)
swift test --package-path ios

# Signed-out simulator build and tests (Xcode 16+, iOS 17 simulator)
xcodebuild -project ios/Resonance.xcodeproj -scheme Resonance \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test
```

`ios/tools/generate_project.rb` regenerates the committed Xcode project. See
[docs/IOS_PARITY.md](docs/IOS_PARITY.md) for the feature-by-feature parity table
and [docs/IOS_VERIFICATION.md](docs/IOS_VERIFICATION.md) for actual local and
hosted results.

## Benchmarks

No benchmark is published. The app reports timings for a single user-triggered
measurement; it is not a throughput or network-qualification benchmark.

## Limitations

- One resolved address is attempted; there is no Happy Eyeballs or multi-address
  fallback.
- Redirects are classified but not followed.
- HTTP/1.0 and HTTP/1.1 only; ALPN and HTTP/2 are not implemented.
- The response body is discarded after 64 KiB and never persisted.
- This is not a browser reachability test, ICMP ping, or a measurement of
  physical Wi-Fi, cellular or VPN quality.
- No background monitoring, scheduled probes, analytics or cloud sync.
- Instrumented coverage depends on an emulator/device and was not executed in
  the local verification above.
- iOS TLS is implemented over the measured socket with SecureTransport, but the
  automated simulator suite currently exercises plain HTTP loopback only; a
  successful TLS handshake is a macOS/device integration check.
- Room retains at most 2,000 attempts; older rows are pruned.

## Roadmap (NOT IMPLEMENTED)

- Multi-address connection racing with documented ordering.
- HTTP/2 and ALPN support.
- Optional scheduled measurements with explicit foreground constraints.
- Aggregate trend views over locally stored history.
- Additional export schemas and import.
- Physical-network qualification.

## License

MIT; see [LICENSE](LICENSE).
