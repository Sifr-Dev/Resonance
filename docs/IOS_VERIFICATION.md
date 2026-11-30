# Resonance iOS verification evidence

Recorded 2026-11-30. Commands and results below are copied from actual runs.
Local Linux results and hosted macOS results are deliberately separated.

## Environment

- Host for portable tests: Linux x86-64, Docker image `swift:6.1` (the
  workstation has no native Swift/Xcode installation).
- Hosted macOS: GitHub Actions `macos-15`, Xcode 16.4, iPhone 16 Pro
  simulator, iOS runtime selected with `OS=latest`. Final code run:
  [46399994456](https://github.com/Sifr-Dev/Resonance/actions/runs/46399994456)
  at `079560c`.
- Xcode project: `ios/Resonance.xcodeproj`, object version 60, iOS 17
  deployment target, unsigned simulator build.

## Portable core and data tests (Linux, local + hosted)

Command (local, from the repository root):

```sh
docker run --rm -u 1000:1000 -e HOME=/tmp \
  -v "$PWD/ios:/pkg" -w /pkg swift:6.1 swift test
```

Result: **57 tests, 0 failures, 0 unexpected failures**. After reducing the
retention fixture to a 10-row limit, the suite completes in **1.28 s** locally
and **2.021 s** in the final hosted Linux CI job.

Coverage:

- `TargetParserTests` (9): normalization, IDN/Punycode, bracketed IPv6, IPv4,
  query-only URLs, credentials/fragments/whitespace rejection, invalid hosts
  and ports, size ceiling, exact messages.
- `RedirectClassifierTests` (9): downgrade, cross-origin, userinfo rejection,
  relative resolution, non-default ports, unparsable/non-HTTP locations,
  protocol-relative locations, redirect status set, boundary copy.
- `MeasurementExporterTests` (5): JSONL envelope/schema, CSV quoting, schema-2
  redirect fields, empty exports, millisecond timestamps.
- `ProbeLoopbackTests` (28): real loopback sockets for content-length and
  chunked bodies, oversized/truncated bodies, invalid framing, 4xx/5xx as
  completed measurements, DNS failure/timeout, connect refusal, header and
  total timeouts, cancellation, interim 1xx (103→200, 100→204, counted, 101,
  unbounded, interim-only EOF, header timing), and redirect boundaries.
- `HistoryStoreTests` (6): success/failure round-trip, retention ordering,
  clear, settings persistence, corrupt-file recovery, Codable round-trip.

## iOS app unit tests (hosted simulator)

Command (CI):

```sh
xcodebuild -project ios/Resonance.xcodeproj -scheme Resonance \
  -destination "platform=iOS Simulator,name=iPhone 16 Pro,OS=latest" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath build/Resonance-<timestamp>.xcresult \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  test
```

Result: `ResonanceTests` **8 tests, 0 failures** (18.335 s); `ResonanceUITests`
**4 tests, 0 failures** (64.598 s). The app and test bundles compiled without
signing secrets. No archive/export or device install is attempted in CI.

## End-to-end simulator measurement

`testRealLoopbackMeasurementCompletesAndEntersHistory` starts a real
`NWListener` HTTP server inside the UI test runner, binds it to
`127.0.0.1:<ephemeral>`, types that URL into the app, runs the measurement, and
asserts:

- the result card is present and its accessibility label contains `HTTP 200`;
- switching to History shows `1 stored on this device · maximum 2,000`;
- the persisted row is addressable as `history_measurement_1`.

This exercises the app’s real `getaddrinfo` numeric shortcut, POSIX TCP
connection, HTTP/1.1 request/response framing, bounded body read, history
persistence and SwiftUI state — not a mocked screen. Screenshots are attached
to the `.xcresult` artifact by the test; they are verification evidence, not
marketing images.

## Hosted CI

- Workflow: `.github/workflows/ios.yml`
- Run: [46399994456](https://github.com/Sifr-Dev/Resonance/actions/runs/46399994456)
- Commit: `079560c0424880066f0f80245acf73c84f94e520`
- Jobs: `Portable Swift core (Linux)` **success**, `Build and test iOS
  simulator (macOS, unsigned)` **success**.

## Android preservation

`git diff main -- app` is empty for this branch: no Android source, resource,
manifest, Gradle or test file was modified. The existing Android verification
workflow and its recorded results remain the Android evidence. The iOS module
is additive under `ios/`; the only shared-file edits are documentation,
`project.json` metadata, `.gitignore` and the new CI workflow.

## Defects found and fixed during this work

1. The local Swift package reference was initially one directory too high; CI
   resolved `/Package.swift` instead of `/ios/Package.swift`.
2. `SSLDisposeContext` is not exposed by the current iOS SDK and Core Foundation
   objects are ARC-managed; the TLS context is released by ARC.
3. iOS SecureTransport does not expose `SSLCipherSuiteGetName`; common IANA
   cipher names are mapped and unknown suites fall back to their numeric ID.
4. `AI_ADDRCONFIG` could suppress numeric loopback resolution on the
   simulator; numeric hosts now bypass the resolver, matching Android.
5. The result card’s accessibility label intentionally wraps its children, so
   the UI test now asserts the button label instead of a child static text.
6. A localization pass moved static SwiftUI labels to `LocalizedStringKey`
   while keeping dynamic technical/export strings verbatim.

## Not yet verified (explicit)

- Physical iPhone install and launch; only the simulator was used.
- A successful real TLS handshake on-device or in CI. The TLS code paths
  compile for iOS and use platform trust, but the automated end-to-end test is
  plain HTTP loopback. A public-host TLS test would add external-network
  flakiness; it remains a manual/device integration check.
- Certificate mismatch/untrusted-chain classification against a device trust
  store.
- The physical local-network permission prompt (the simulator suite does not
  surface it reliably).
- Arabic RTL visual review, largest Dynamic Type sizes, VoiceOver traversal,
  and the system document picker save flow.
- Signed archive/App Store validation; no signing identity is present.
- Background/suspension behaviour on a physical device. The product has no
  background monitoring or scheduled probes by design.
