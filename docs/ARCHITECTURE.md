# Resonance architecture

**English** | [العربية](ar/ARCHITECTURE.md)

Resonance is a one-shot, user-triggered HTTP and HTTPS measurement app for
Android and iOS. The Android client is Kotlin with Jetpack Compose and Room. The
iOS client is SwiftUI over a portable Swift package with a JSON history store.
Both clients implement the same contract: platform resolver, real socket,
verified TLS, bounded response read and typed failure.

The app has no service, periodic job, push handler, startup network call,
telemetry SDK or ambient traffic. A measurement starts from the UI, runs in the
foreground and produces one local record or no record at all.

## Platform toolchain

Android:

- AGP 9.5.2 with its embedded Kotlin 2.2.10 and Gradle wrapper 9.6.0.
- `compileSdk` and `targetSdk` 36, `minSdk` 26, Build Tools 36.0.0 and Java 17
  bytecode.
- Compose BOM 2026.11.01 with explicit resolution to Compose 1.10.0,
  Material3 1.4.0, Material 1.7.8 and Lifecycle 2.10.0, the versions that build
  against SDK 36.
- Room 2.8.5 with KSP, DataStore Preferences 1.3.0 and Kotlin coroutines.

iOS:

- Swift 6.1 package with an iOS 17 deployment target and an Xcode 16 project.
- `ResonanceCore` holds URL parsing, the measurement engine, HTTP framing,
  redirect classification, POSIX transport, SecureTransport TLS and export.
- `ResonanceData` holds the bounded JSON history and last-target settings.
- `ResonanceTheme` holds the design tokens used by the SwiftUI app.
- `App/` holds the SwiftUI screens, application state, localisation and export
  document flow. `ios/tools/generate_project.rb` regenerates the committed
  Xcode project.

`ResonanceCore` does not depend on SwiftUI or UIKit, so URL parsing, HTTP
framing, timing and redirect classification can build and test on Linux. The
POSIX transport and `getaddrinfo` resolver also build there. The SecureTransport
file compiles only where the `Security` framework exists.

## Measurement pipeline

### 1. Target validation

`TargetParser` accepts absolute `http://` and `https://` URLs only. It limits the
URL to 2,048 UTF-16 units, validates the authority and port, normalizes DNS names
through IDN, accepts bracketed IPv6 and rejects userinfo, fragments, whitespace
and malformed IP or DNS input. The normalized target keeps the explicit port only
when it is not the scheme default. No URL credentials are accepted or persisted.

### 2. Name resolution

Android uses `DnsResolver` on API 29 and newer, querying A and AAAA with
`FLAG_NO_RETRY` and the system resolver cache, then returns the distinct
addresses. On API 26 to 28 it uses `InetAddress.getAllByName` and labels that
fallback in code. Numeric IPv4 and IPv6 addresses skip DNS. iOS uses
`getaddrinfo` through the system resolver and also short-circuits numeric
addresses before calling it.

Both clients attempt the first address returned. This is a deliberate scope
choice. It is not Happy Eyeballs, browser connection racing or a fallback across
address families.

### 3. TCP

Android creates a plain `Socket` and calls `connect` with a bounded timeout, then
sets `TCP_NODELAY`. iOS creates a non-blocking POSIX socket, connects with
`poll`-based timeout handling and sets `TCP_NODELAY`. The TCP stage measures the
connect call only. It does not include DNS.

### 4. TLS

For HTTPS, Android wraps the already measured socket in a platform `SSLSocket`.
Passing the host to the socket factory enables SNI. The platform trust manager
validates the chain, then
`HttpsURLConnection.getDefaultHostnameVerifier()` verifies the endpoint identity.
There is no trust-all manager, no disabled certificate check and no permissive
custom hostname policy.

iOS uses SecureTransport over the measured TCP socket. It sets the peer domain
name for SNI and evaluates the chain with `SecTrustEvaluateWithError` plus
`SecPolicyCreateSSL(true, serverName)`. The system trust store is the only trust
source. SecureTransport is deprecated by Apple, but it preserves the separate TCP
and TLS stage boundaries. `Network.framework` combines connection and TLS state
and would erase the split between TCP and TLS time, which is part of the product
contract.

The TLS stage includes the handshake, certificate chain validation and hostname
verification. A certificate decision is a `tls_certificate` failure, separate
from other TLS errors.

### 5. Request

The client writes one request and reads one response:

```http
GET /path?query HTTP/1.1
Host: example.com
User-Agent: Resonance/0.1 <platform>
Accept: */*
Accept-Encoding: identity
Connection: close
```

The path and query come from the validated target. The request asks for identity
encoding, so byte counts are not compressed sizes. The app does not offer ALPN,
does not reuse connections and does not send cookies or authorization headers.

The Android header stage begins before the request is written, so the write is
inside that stage. The iOS engine writes the request before it opens the header
stage, so the write is inside total and first-response-byte but outside
`http_headers`. The iOS stage starts at the first read of the response.

### 6. Response heads and interim responses

The parser accepts HTTP/1.0 and HTTP/1.1 status lines. Headers are capped at
32 KiB. `Content-Length`, EOF framing and chunked framing are supported.
Conflicting `Content-Length` values, `Transfer-Encoding` other than a single
`chunked`, and ambiguous framing are `http_protocol` failures.

Interim `1xx` heads are consumed until a final status arrives. The final status
is the one recorded, the count is stored in `interim_responses`, and the header
stage covers the whole interim exchange. `101 Switching Protocols` is an
`http_protocol` failure because the probe never upgrades the connection. More
than eight interim heads is also a protocol failure, so a server cannot hold the
probe in `1xx` chatter until the overall deadline. An interim-only response that
ends at EOF is `http_failure`, never a completed "HTTP 103" measurement.

### 7. Redirect classification

Redirects are never followed. For status 300, 301, 302, 303, 305, 307 or 308,
the first `Location` header is reduced to `scheme://authority` and classified
against the measured origin:

- `same_origin`: same scheme, host and port.
- `cross_origin`: another HTTP(S) origin.
- `upgrade`: HTTP to HTTPS.
- `downgrade`: HTTPS to HTTP.
- `unresolved`: absent, relative beyond the origin, non-HTTP(S), unparsable or
  carrying userinfo.

Path, query, fragment and credentials are dropped, so redirect tokens and
credentials are never persisted. The classification happens when the final head
is read, so a `3xx` whose body later fails still reports where the server
pointed. A `Location` header on a non-redirect status is ignored.

### 8. Body

The body is read after the final head. A declared `Content-Length` larger than
64 KiB fails before reading. Otherwise the reader consumes up to 64 KiB using
content length, EOF or chunked framing, counts bytes and discards them. A body
that ends before its declared length is `body_failure`. A chunked body that
exceeds the limit is `body_too_large`. No response body, cookie, authorization
header, request header or TLS secret is stored.

### 9. Cancellation

Cancellation closes the active socket and propagates `CancellationException` or
`CancellationError`. Cancelled attempts are not persisted. On Android API 29 and
newer the resolver receives a `CancellationSignal`; on API 26 to 28 cancellation
of the legacy resolver is cooperative. Cancellation during blocking I/O closes
the socket. Leaving the app is not a completed measurement.

## Timing model

### Clock

Every duration uses a monotonic clock:

- Android: `SystemClock.elapsedRealtimeNanos()`, which counts elapsed real time
  since boot, including deep sleep.
- iOS: `clock_gettime(CLOCK_MONOTONIC)`, converted to nanoseconds.

Wall time is captured once as `started_at_epoch_ms` for history ordering and
export. It is never subtracted to produce a duration.

Both clock APIs expose nanoseconds. Actual resolution is the platform clock
source plus the cost of waking the measuring thread and the radio. A reading
below that granularity is measurement noise. The UI formats one decimal
millisecond; exports keep nanoseconds, so the stored value is rounded only for
display.

### Sample boundaries

A sample starts when the probe begins, before DNS. It does not include the tap,
URL parsing and validation, UI composition, persistence or export. On success it
ends after the bounded body read. On failure it ends when the failing stage
raises.

The total therefore includes small inter-stage gaps: socket object setup,
`TCP_NODELAY`, the iOS request write, status checks, redirect classification and
coroutine handoff. Those gaps are not assigned to a stage. The sum of stage
durations can be slightly smaller than the total.

| Field | Starts | Ends | Includes | Excludes |
| --- | --- | --- | --- | --- |
| `dns` | Before the resolver call | Resolver returns | Platform cache lookup and DNS exchange | TCP, TLS, HTTP |
| `tcp` | Before `connect` | Connect returns | SYN and handshake to one address | DNS and TLS |
| `tls` | Before the handshake | Handshake and verification return | Handshake, chain validation, hostname check | TCP and HTTP |
| `http_headers` | Before the request write on Android; after the write on iOS | Final head terminator is read | Request write on Android, server wait, all interim 1xx heads, final head | Body, and the request write on iOS |
| `http_body` | After final head | Framed body end, EOF or limit | Server body delay, body reads, byte count | Headers |
| `first_response_byte` | Before DNS | First byte of the first response head | DNS, TCP, TLS, request write, server wait | Body |
| `total` | Before DNS | Completion or failure | Every stage and the gaps between them | Tap, validation, UI, persistence |

A no-body response such as `204` or `304` still executes the body stage and
reports zero bytes. A numeric target can have a DNS stage near zero because no
network lookup occurred. A cached resolver answer shortens DNS similarly; the
stage measures the resolver call, not a guaranteed network RTT.

On failure, the stages list contains only stages that completed. The failed
stage is reported separately as `failure_stage` and
`failed_stage_duration_ns`, and the total runs to the moment the failure was
recorded.

### Reading the numbers

A sample answers "what did this one request experience on this device now?". It
does not answer "how fast is this network?" or "which device is faster?".

Phone and desktop numbers differ for concrete reasons:

- A cellular or Wi-Fi radio may be in a low-power state and must wake before the
  first packet leaves.
- The path, resolver, DNS cache, TLS session cache, server anycast route and
  IPv4 or IPv6 choice can differ between devices.
- The CPU, scheduler policy and background load change TLS and parsing cost.
- One sample has no distribution. It is not a percentile or a mean.

The same reasoning applies between two runs on one device: a cold DNS lookup and
a cold TLS handshake are not comparable to a cached repeat, even though the app
always opens a new connection. The platform TLS stack can resume a cached
session; that appears as a shorter TLS stage and is platform behaviour, not a
connection reused by the app.

## Typed failure model

A result is `SUCCESS` or `FAILURE`. A success has a final HTTP status, stage
timings, the resolved address and any TLS, interim and redirect metadata. A
failure carries the stage that failed, a failure code, a canonical English
message and the duration of the failed stage.

| Code | Stage | Boundary |
| --- | --- | --- |
| `dns_failure` | DNS | Resolver error or no addresses. |
| `dns_timeout` | DNS | Resolver exceeded eight seconds. |
| `tcp_failure` | TCP | Connect refused, unreachable or otherwise failed. |
| `tcp_timeout` | TCP | Connect exceeded eight seconds. |
| `tls_failure` | TLS | Handshake failed for a non-certificate reason. |
| `tls_certificate` | TLS | Chain untrusted, certificate invalid or hostname mismatch. |
| `tls_timeout` | TLS | Handshake exceeded ten seconds. |
| `http_failure` | Headers or body | Connection closed or HTTP I/O error. |
| `http_protocol` | Headers | Invalid status line, headers or framing; 101; too many interim heads. |
| `http_timeout` | Headers | Head read exceeded fifteen seconds. |
| `body_too_large` | Body | Declared or observed body exceeds 64 KiB. |
| `body_timeout` | Body | Body read exceeded ten seconds. |
| `body_failure` | Body | Body ended early or could not be read. |
| `total_timeout` | Current stage | The whole measurement exceeded 45 seconds. |

`4xx` and `5xx` are completed measurements. A `3xx` is a completed measurement
with a redirect classification. The failure model is for transport, TLS,
protocol and bound violations, not for HTTP status semantics.

Android stores the canonical English message and displays it. iOS stores the
same canonical message for exports and localises the displayed message by
failure key. Technical values such as stage wire names, URLs and cipher names
are rendered verbatim on both platforms.

## Persistence and export

Android stores completed successes and failures in one Room table. Schema 2 adds
nullable `interimResponses`, `redirectTarget` and `redirectKind` columns through
a shipped `MIGRATION_1_2`; existing rows keep `NULL` rather than a backfilled
value. The newest 2,000 rows are retained. DataStore stores only the last
normalized target, written after a completed measurement.

iOS stores the same bounded history in one JSON file under Application Support,
written atomically. Retention, ordering and the 2,000-row ceiling match Android.
The folder is excluded from backup. The last target is the only setting.

Export is user initiated:

- Android writes through the Storage Access Framework.
- iOS writes through the system document picker with a `FileDocument`.
- JSONL uses the `resonance.measurements` envelope, version 2, and a
  `schema_version` on every record.
- CSV uses a `schema_version` column and CRLF line endings.
- Schema 2 is a strictly additive change over schema 1: three new fields, no
  renamed or retyped field.

Exporters stream UTF-8 and escape JSON and CSV values. Response bodies, cookies,
authorization, request headers and TLS private or session secrets are absent from
the data model, so they cannot leak into an export.

## Privacy and network behaviour

- No analytics, telemetry, crash reporting SDK, advertising identifier or cloud
  sync.
- No network traffic at launch and no traffic without a button press.
- No background service, scheduled probe, push handler or polling loop.
- The only network operation is the user-triggered GET and its resolver and TLS
  work.
- History and exports stay on the device. Android backup rules and the iOS
  backup exclusion keep both stores out of device backups.
- Android declares `INTERNET` and `ACCESS_NETWORK_STATE`. iOS shows the system
  local-network prompt when a target requires it, with an Info.plist usage string
  that describes the single user-initiated request.

## Deliberate limits

- One resolved address per run; no Happy Eyeballs or multi-address fallback.
- HTTP/1.0 and HTTP/1.1 only; ALPN and HTTP/2 are not implemented.
- Redirects are classified, never followed.
- Bodies are bounded at 64 KiB and discarded.
- History is bounded at 2,000 records.
- The app is not a browser, ICMP probe, throughput benchmark or physical-network
  qualification tool.
- A signed Android release requires the owner's keystore. No signing secret is
  committed.
