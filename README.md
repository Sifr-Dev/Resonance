<p align="center"><img src="assets/brand/product.svg" alt="Resonance" width="64" height="64"></p>

# Resonance

**English** | [العربية](README.ar.md)

[![Kotlin](https://img.shields.io/badge/KOTLIN-7f52ff?style=for-the-badge&logo=kotlin&logoColor=white&labelColor=1b1f27)](https://kotlinlang.org/)
[![Android](https://img.shields.io/badge/ANDROID-API%2026%2B-3ddc84?style=for-the-badge&logo=android&logoColor=0b0d10&labelColor=1b1f27)](https://developer.android.com/)
[![Swift](https://img.shields.io/badge/SWIFT-5-F05138?style=for-the-badge&logo=swift&logoColor=white&labelColor=1b1f27)](https://swift.org/)
[![iOS](https://img.shields.io/badge/iOS-17%2B-000000?style=for-the-badge&logo=apple&logoColor=white&labelColor=1b1f27)](https://developer.apple.com/ios/)
[![CI](https://img.shields.io/github/actions/workflow/status/Sifr-Dev/Resonance/verification.yml?branch=main&style=for-the-badge&label=CI&labelColor=1b1f27)](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml)
[![iOS CI](https://img.shields.io/github/actions/workflow/status/Sifr-Dev/Resonance/ios.yml?branch=main&style=for-the-badge&label=iOS%20CI&labelColor=1b1f27)](https://github.com/Sifr-Dev/Resonance/actions/workflows/ios.yml)
[![License: MIT](https://img.shields.io/badge/LICENSE-MIT-2ea043?style=for-the-badge&labelColor=1b1f27)](LICENSE)

Resonance measures one HTTP or HTTPS request at a time on Android and iOS. It
resolves the host through the platform resolver, opens a fresh TCP socket to the
first returned address, performs a verified TLS handshake for HTTPS, writes one
`GET`, reads a bounded response, and reports DNS, TCP, TLS, header and body time
separately. A run ends as either a completed measurement or a typed failure that
names the stage that failed and how long that stage ran.

Nothing is measured unless you press the button. There is no polling, no
background monitor, no telemetry and no network call at launch.

## Platform requirements

| | Android | iOS |
| --- | --- | --- |
| Minimum OS | Android 8.0, API 26 | iOS 17 |
| UI | Kotlin and Jetpack Compose | SwiftUI |
| Local history | Room, 2,000 newest rows | JSON file, 2,000 newest rows |
| Build toolchain | JDK 17, Android SDK 36, Build Tools 36.0.0 | Xcode 16 or newer, Swift 6.1, iOS 17 SDK |

The Android app uses `minSdk 26`, `targetSdk 36` and `compileSdk 36`. The iOS
app is a Swift package plus a committed Xcode project. Both targets share the
same measurement contract and the same wire names for stages and failures.

## What it measures

One run performs exactly one request:

| Measurement | What the sample contains |
| --- | --- |
| DNS | The platform resolver call for the host. Numeric addresses skip DNS. Android queries A and AAAA; iOS uses `getaddrinfo`. |
| TCP | `connect` to the first address returned by the resolver. One attempt, no racing between addresses. |
| TLS | The TLS handshake and certificate validation for HTTPS, including SNI and hostname verification. Plain HTTP has no TLS stage. |
| Request and headers | The wait for and read of every response head up to the final status. On Android the header stage also contains the request write; on iOS the write finishes before that stage starts. Interim `1xx` heads are included. |
| Body | Reading the response body until its framed end, EOF, or the 64 KiB limit. The bytes are counted and discarded. |
| First response byte | Time from the start of the probe to the first byte of the first response head. It includes DNS, TCP, TLS, request write and the server's wait, but not the body. |
| Total | The complete probe interval, from before DNS to after the bounded body read. |

The request is `HTTP/1.1` with `Connection: close`, `Accept-Encoding: identity`
and a small `Resonance/0.1` user agent. The app does not offer ALPN, so the
connection stays on HTTP/1.1. The response parser also accepts HTTP/1.0 replies.

`4xx` and `5xx` are completed HTTP measurements, not transport failures. A `3xx`
is completed too: the redirect is classified but never followed. The first
`Location` header is reduced to `scheme://authority` and recorded as
`same_origin`, `cross_origin`, `upgrade`, `downgrade` or `unresolved`. Path,
query, fragment and credentials are dropped, so redirect tokens never enter
history or exports.

Interim `1xx` heads are consumed until the final status arrives. The count is
stored in `interim_responses`, and the header stage covers the whole interim
exchange. `101 Switching Protocols` is an `http_protocol` failure because the
probe never upgrades the connection. More than eight interim heads, or an
interim-only response that ends at EOF, are also failures rather than completed
measurements.

## What it does not measure

- Browser or app rendering, page load, JavaScript execution or resource loading.
- Throughput, packet loss, jitter, ICMP latency or physical radio quality.
- Multiple address families in parallel. There is no Happy Eyeballs and no
  multi-address fallback.
- HTTP/2, HTTP/3 or ALPN negotiation.
- Redirect targets. They are classified and recorded, never fetched.
- Proxies, captive portals, VPN configuration or DNS-over-HTTPS behaviour. The
  app uses the platform resolver and the platform socket stack, including any
  proxy or VPN that the OS applies.
- Connection reuse, cookies, authentication or cached response bodies. Every
  run opens a new socket and sends no credentials.
- Scheduled or background measurements. The app has no service, worker, push
  handler or periodic job.
- Network history trends. History is a bounded local list with export, not an
  analytics dashboard.

## Typed failures

A result has an outcome of `SUCCESS` or `FAILURE`. A failure carries
`failure_stage`, `failure_code`, `failure_message` and
`failed_stage_duration_ns`. Stages completed before the failure keep their
timings; the failed stage is represented by its own duration and is not added to
the stage list.

| Code | Stage | Meaning |
| --- | --- | --- |
| `dns_failure` | DNS | The resolver could not resolve the host. |
| `dns_timeout` | DNS | Resolution exceeded its time limit. |
| `tcp_failure` | TCP | A TCP connection could not be established. |
| `tcp_timeout` | TCP | The TCP connect exceeded its time limit. |
| `tls_failure` | TLS | The secure connection could not be established for a reason other than a certificate decision. |
| `tls_certificate` | TLS | The certificate chain is untrusted, or the certificate does not match the hostname. |
| `tls_timeout` | TLS | The handshake exceeded its time limit. |
| `http_failure` | Headers or body | The server closed the connection or an HTTP I/O error occurred. |
| `http_protocol` | Headers | The response status line, headers or framing are invalid or unsupported. |
| `http_timeout` | Headers | Waiting for response headers exceeded its time limit. |
| `body_too_large` | Body | The declared or observed body exceeds the 64 KiB limit. |
| `body_timeout` | Body | Reading the body exceeded its time limit. |
| `body_failure` | Body | The body ended before its declared length, or could not be read. |
| `total_timeout` | Current stage | The whole measurement exceeded its 45 second limit. |

Stage timeouts are eight seconds for DNS, eight for TCP, ten for TLS, fifteen for
headers, ten for body and forty five for the whole run. Certification failures
are separated from generic TLS failures because they mean a different thing:
the server was reachable, but its identity was not accepted.

The failure message is canonical English in stored history and exports, so a
consumer sees stable text. The iOS UI localises the message by failure key while
keeping the exported value canonical. The Android UI displays the canonical
message directly.

## Timing model

All durations come from a monotonic clock, never from wall time. Android uses
`SystemClock.elapsedRealtimeNanos()`; iOS uses `clock_gettime(CLOCK_MONOTONIC)`.
Wall time is stored only as `started_at_epoch_ms` so history can be ordered and
exported with a timestamp. It is never used for a duration.

A sample begins when the probe starts, before DNS. It excludes the tap, URL
validation, UI composition and the write to local history or an export file.
On a success it ends after the bounded body read. On a failure it ends when the
failing stage raises. The total therefore includes small gaps between stages
that are not attributed to any stage: socket setup, the iOS request write,
status checks, redirect classification and coroutine handoff.

Stage timings do not overlap. A stage starts immediately before its work and ends
when that work completes. On Android the header stage includes the request write.
On iOS the write happens immediately before the header stage, so it is inside
total and first-response-byte but outside `http_headers`. The header stage on
both platforms includes the wait for the first response and the full head read.
The body stage begins after the final head terminator. For `204`, `304` or
another no-body response, the body stage still runs and reports zero bytes.

The clock APIs expose nanoseconds, but neither platform promises nanosecond
accuracy. The useful resolution is the platform clock tick plus scheduler
wake-up and radio latency. The UI prints one decimal millisecond and exports keep
nanoseconds, so the stored value is not rounded twice. A difference below the
clock tick is noise, not a network finding.

Phone and desktop numbers differ for reasons that are part of the measurement:

- A phone radio may be idle and must wake before the first packet leaves. Wi-Fi
  power save and cellular paging add latency that does not exist on Ethernet.
- The network path, DNS cache state, resolver choice, TLS session cache and
  server anycast route can differ between devices even for the same URL.
- A phone has a different CPU, scheduler policy and background load from a
  desktop, which changes the cost of the TLS handshake and response parsing.
- One sample is one sample. It is not a percentile, a mean or a network
  qualification. Two single runs from two devices are not a benchmark.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the stage boundaries and the
full architecture.

## Build from source

Requirements: JDK 17, Android SDK platform 36, Build Tools 36.0.0 and
platform-tools. Set `ANDROID_HOME` or `ANDROID_SDK_ROOT`, or put `sdk.dir` in
`local.properties`. The Gradle wrapper supplies Gradle 9.6.0.

```sh
git clone https://github.com/Sifr-Dev/Resonance.git
cd Resonance
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk
export ANDROID_HOME=/path/to/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" \
  "platforms;android-36" "build-tools;36.0.0" "platform-tools"
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

The debug APK is written to `app/build/outputs/apk/debug/app-debug.apk`. The
release build with R8 and resource shrinking runs with:

```sh
./gradlew --max-workers=2 :app:assembleRelease
```

No signing key is committed. Without `keystore.properties`, the release build
produces `app-release-unsigned.apk`; that is expected, not a failed build.

The iOS app lives in `ios/` as a local Swift package plus the committed
`ios/Resonance.xcodeproj` project. Open the project in Xcode 16 or newer, select
the `Resonance` scheme and an iOS 17 simulator or device, and build. The portable
modules in `ResonanceCore` and `ResonanceData` target Swift 6.1 and have test
targets in the project. This document does not report an iOS build result: the
verification environment for this release has no macOS and no Swift toolchain.

## Verification

Run on this checkout with JDK 17 and Android SDK 36:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

Result: `BUILD SUCCESSFUL`. The JVM suite ran 47 tests across seven classes with
0 failures, 0 errors and 0 skipped. `lintDebug` passed, and
`app/build/outputs/apk/debug/app-debug.apk` was assembled at 19,936,133 bytes.

The 21 instrumented tests in `app/src/androidTest` need a booted device or
emulator and were not run here. They are not counted in the 47. The release
build, unsigned release artifact and the exact commands are recorded in
[docs/VERIFICATION.md](docs/VERIFICATION.md).

## Architecture at a glance

```text
app/src/main/java/io/resonance/observability
  probe/NetworkProbe.kt          staged DNS/TCP/TLS/HTTP engine
  probe/SystemResolver.kt        Android resolver wiring
  probe/RedirectClassifier.kt    redirect boundary classification
  probe/Measurement.kt           result model, limits and typed outcomes
  data/                          Room database, DAO, history and settings
  export/MeasurementExporter.kt  versioned JSONL and CSV export
  ui/                            Compose screen and view model
app/src/test                     JVM unit and loopback fixture tests
app/src/androidTest              Room, TLS, probe and Compose device tests
ios/Sources/ResonanceCore        parsing, HTTP framing, probe, TLS and export
ios/Sources/ResonanceData        bounded JSON history and last target
ios/App                          SwiftUI screens, state and localisation
docs/                            architecture and verification
```

## Local history and export

Both platforms keep at most 2,000 completed measurements, newest first. A
completed failure is stored like a success. Cancellation is not stored. Response
bodies, cookies, authorization headers, request headers and TLS secrets are never
written to history.

Android uses Room schema 2 with a shipped `MIGRATION_1_2` that only adds nullable
`interimResponses`, `redirectTarget` and `redirectKind` columns. Existing rows
keep `NULL`, not a backfilled value. iOS writes a single JSON file atomically and
applies the same retention and ordering rules. Backups exclude both measurement
and settings stores.

Export is user initiated and local. Android writes through the Storage Access
Framework. iOS uses the system document picker. JSONL has the envelope
`{"format":"resonance.measurements","version":2,...}` and a `schema_version` on
every record. CSV has a `schema_version` column. Schema 2 is additive over schema
1: three new fields, no renamed or retyped field.

## Benchmarks

No benchmark is published. Resonance reports the timings of one user-triggered
request. It is not a throughput test, a network qualification or a comparison
between devices.

## Limits

- One resolved address is attempted. There is no Happy Eyeballs or address
  fallback.
- HTTP/1.0 and HTTP/1.1 only. ALPN and HTTP/2 are not implemented.
- Redirects are classified, not followed.
- The response body is discarded after 64 KiB and never persisted.
- Room and iOS history retain at most 2,000 rows; older rows are pruned.
- The app is not a browser reachability test, ICMP ping or a measurement of
  physical Wi-Fi, cellular or VPN quality.
- Instrumented tests need an emulator or device. CI runs them on an API 36
  emulator; a local run needs a booted device.
- A signed release needs the owner's keystore. The repository contains no signing
  secret.

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="assets/brand/lockup-horizontal-light.svg"><img src="assets/brand/lockup-horizontal-dark.svg" alt="Sifr" width="240"></picture><br><sub><a href="https://sifr.is-a.dev/p/resonance/">Resonance</a> · part of <a href="https://sifr.is-a.dev">Sifr</a> · <a href="assets/brand/README.md">Brand assets</a></sub></p>

## License

MIT; see [LICENSE](LICENSE).
