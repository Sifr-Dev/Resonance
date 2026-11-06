# Resonance verification

**English** | [العربية](ar/VERIFICATION.md)

This file records what was executed on this checkout and what it produced. A
command appears here only after it ran. Checks that need hardware or an operating
system that this environment does not have are listed separately and are not
counted as passing.

## Environment

- Linux x86-64.
- OpenJDK 17.0.21.1 as `JAVA_HOME`.
- Gradle 9.6.0 from the repository wrapper.
- Android SDK platform 36, Build Tools 36.0.0 and platform-tools 37.0.3,
  installed with the command-line tools.
- AGP 9.5.2 with built-in Kotlin 2.2.10, Compose BOM 2026.11.01 with the
  SDK-36-compatible resolution in `app/build.gradle.kts`, Room 2.8.5 and
  DataStore 1.3.0.

## JVM unit tests

Command:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest --rerun-tasks
```

Result: `BUILD SUCCESSFUL in 9s`, 29 actionable tasks, all executed. The suite
contains 47 tests across seven classes, with 0 failures, 0 errors and 0 skipped.

| Class | Tests | Result |
| --- | --- | --- |
| `MeasurementMappingTest` | 1 | pass |
| `MeasurementExporterTest` | 4 | pass |
| `InterimResponseTest` | 8 | pass |
| `LocalHttpFixtureTest` | 12 | pass |
| `LocalTlsFixtureTest` | 1 | pass |
| `RedirectBoundaryTest` | 14 | pass |
| `TargetParserTest` | 7 | pass |

The JVM suite covers the logic that does not need an Android device:

- URL parsing: absolute HTTP(S), 2,048-unit ceiling, IDN and Punycode,
  bracketed IPv6, ports, credentials and fragment rejection, exact messages.
- HTTP framing over real loopback sockets: `Content-Length`, chunked bodies,
  EOF bodies, truncated bodies, oversized bodies, invalid status lines,
  conflicting lengths, ambiguous framing, and `4xx`/`5xx` as completed
  measurements.
- Timing and failure mapping: DNS, TCP, headers, body, first byte and total;
  stage timeouts, connect refusal, DNS failure and cancellation.
- Interim `1xx`: 103 then 200, 100 then 204, several interims counted, zero
  interims reported as zero, 101 rejected, twelve interims rejected, and the
  interim-only EOF failure. The timing fixture reads the request before sending
  the 103 head, so the header stage starts before the server's delay and the
  assertion tests stage coverage rather than thread scheduling.
- TLS: a real JSSE handshake through a recording TCP proxy. The probe classifies
  an untrusted certificate as `tls_certificate`, does not read HTTP headers after
  the failure, and sends a ClientHello containing the requested SNI name.
- Redirects: same-origin, cross-origin, upgrade, downgrade, unresolved,
  userinfo rejection, relative resolution, non-default ports, unparsable and
  non-HTTP locations, duplicate `Location`, and a redirect recorded through a
  body failure.
- Export: JSONL envelope and schema, CSV quoting, schema-2 redirect fields,
  empty exports and millisecond timestamps.

## Debug build and lint

Command:

```sh
./gradlew --max-workers=2 :app:lintDebug :app:assembleDebug --rerun-tasks
```

Result: `BUILD SUCCESSFUL in 1m 20s`, 49 actionable tasks, all executed.
`lintDebug` passed with `warningsAsErrors`. The debug APK is
`app/build/outputs/apk/debug/app-debug.apk`, 19,936,133 bytes.

`aapt2 dump badging` reports:

```
package: name='io.resonance.observability' versionCode='1' versionName='0.1.0' compileSdkVersion='36'
minSdkVersion:'26'
targetSdkVersion:'36'
```

## Release build

Command:

```sh
./gradlew --max-workers=2 :app:assembleRelease
```

Result: `BUILD SUCCESSFUL in 4s`. R8 minification and resource shrinking ran
and produced `app/build/outputs/apk/release/app-release-unsigned.apk`,
1,467,274 bytes.

The repository contains no signing key. `keystore.properties` is absent, so the
release artifact is unsigned by design. Verification of the artifact confirms
the expected state:

```sh
apksigner verify --verbose app/build/outputs/apk/release/app-release-unsigned.apk
```

Result: `DOES NOT VERIFY`, `ERROR: Missing META-INF/MANIFEST.MF`. This is the
correct result for an unsigned APK, not a build failure. A signed release needs
the owner's keystore and is not claimed here.

## Instrumented tests

The instrumented suite holds 21 `@Test` methods across six classes:

- `DatabaseMigrationTest`: opens a schema-1 file, runs the shipped
  `MIGRATION_1_2`, and lets Room validate the result against exported schema 2.
- `PersistenceIntegrationTest`: repository and database round-trip.
- `RoomHistoryTest`: retention, ordering and clear.
- `AndroidRealProbeTest`: real loopback HTTP, TLS and redirect paths on a
  device.
- `AndroidTlsFixtureTest`: platform TLS classification on a device.
- `ResonanceComposeTest`: Compose navigation and state rendering.

They were not run. No device or emulator is attached to this environment:

```sh
adb devices
```

```
List of devices attached
```

The CI workflow runs them on an API 36 emulator, but that hosted result is not a
local result and is not reported as one.

## iOS

The iOS client was not built or tested here. This machine has no macOS, no Xcode
and no Swift toolchain. The portable Swift package, the Xcode project and the
SwiftUI app are present in `ios/`, and `.github/workflows/ios.yml` defines a
Linux package job and a macOS simulator job. Those jobs are not executed by this
verification.

No iOS test count, simulator result, device install, TLS handshake, certificate
failure, RTL review, Dynamic Type review, VoiceOver traversal or document-picker
save is claimed for this release.

## Not verified

- Instrumented Android tests on an emulator or physical device.
- A physical Android device install, launch and real network run.
- Android release signing. No keystore is present.
- iOS build, unit tests, simulator tests, device install and real TLS.
- Physical Wi-Fi, cellular, VPN and IPv6 qualification.
- Accessibility review beyond the source-level labels and semantics.
- Macrobenchmark, Baseline Profile and performance claims.

## CI definitions

Two workflows are committed:

- `.github/workflows/verification.yml`: JVM unit tests, `lintDebug`, debug APK,
  and instrumented tests on an API 36 emulator.
- `.github/workflows/ios.yml`: portable Swift package tests on Linux and an
  unsigned simulator build and test on macOS.

The workflow files are part of the repository. Their hosted runs are not
evidence for the local results above.
