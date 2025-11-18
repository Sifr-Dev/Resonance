import Foundation

/// Bounds for a single, user-initiated measurement. The values mirror the
/// Android contract in `ProbeConfig.kt` so both clients describe the same
/// operation and the same failure boundaries.
public struct ProbeConfig: Equatable, Sendable {
    public var dnsTimeoutMillis: Int
    public var connectTimeoutMillis: Int
    public var tlsTimeoutMillis: Int
    public var headersTimeoutMillis: Int
    public var bodyTimeoutMillis: Int
    public var totalTimeoutMillis: Int
    public var maxBodyBytes: Int
    public var maxHeaderBytes: Int
    /// Bounds how many interim 1xx responses are consumed for one request.
    public var maxInterimResponses: Int
    /// Product token sent in `User-Agent`. The application layer supplies the
    /// iOS version, matching the platform-aware Android token.
    public var userAgent: String

    public init(
        dnsTimeoutMillis: Int = 8_000,
        connectTimeoutMillis: Int = 8_000,
        tlsTimeoutMillis: Int = 10_000,
        headersTimeoutMillis: Int = 15_000,
        bodyTimeoutMillis: Int = 10_000,
        totalTimeoutMillis: Int = 45_000,
        maxBodyBytes: Int = 65_536,
        maxHeaderBytes: Int = 32_768,
        maxInterimResponses: Int = 8,
        userAgent: String = "Resonance/0.1"
    ) {
        precondition(dnsTimeoutMillis > 0 && connectTimeoutMillis > 0 && tlsTimeoutMillis > 0)
        precondition(headersTimeoutMillis > 0 && bodyTimeoutMillis > 0 && totalTimeoutMillis > 0)
        precondition((1...1_048_576).contains(maxBodyBytes), "Body limit must be between 1 byte and 1 MiB")
        precondition((1_024...65_536).contains(maxHeaderBytes), "Header limit must be between 1 and 64 KiB")
        precondition((0...64).contains(maxInterimResponses), "Interim response limit must be between 0 and 64")
        self.dnsTimeoutMillis = dnsTimeoutMillis
        self.connectTimeoutMillis = connectTimeoutMillis
        self.tlsTimeoutMillis = tlsTimeoutMillis
        self.headersTimeoutMillis = headersTimeoutMillis
        self.bodyTimeoutMillis = bodyTimeoutMillis
        self.totalTimeoutMillis = totalTimeoutMillis
        self.maxBodyBytes = maxBodyBytes
        self.maxHeaderBytes = maxHeaderBytes
        self.maxInterimResponses = maxInterimResponses
        self.userAgent = userAgent
    }
}

public enum StageName: String, CaseIterable, Codable, Hashable, Sendable {
    case dns
    case tcp
    case tls
    case httpHeaders = "http_headers"
    case httpBody = "http_body"

    public var wireName: String { rawValue }
}

public struct StageTiming: Equatable, Codable, Sendable {
    public var stage: StageName
    public var durationNanos: Int64

    public init(stage: StageName, durationNanos: Int64) {
        self.stage = stage
        self.durationNanos = durationNanos
    }
}

public enum FailureKind: String, CaseIterable, Codable, Hashable, Sendable {
    case dnsFailure = "dns_failure"
    case dnsTimeout = "dns_timeout"
    case tcpFailure = "tcp_failure"
    case tcpTimeout = "tcp_timeout"
    case tlsFailure = "tls_failure"
    case tlsCertificate = "tls_certificate"
    case tlsTimeout = "tls_timeout"
    case httpFailure = "http_failure"
    case httpProtocol = "http_protocol"
    case httpTimeout = "http_timeout"
    case bodyTooLarge = "body_too_large"
    case bodyTimeout = "body_timeout"
    case bodyFailure = "body_failure"
    case totalTimeout = "total_timeout"

    public var wireName: String { rawValue }

    /// Canonical English copy. Kept byte-for-byte compatible with the Android
    /// app and exported history; the iOS UI resolves a localized key through
    /// `FailureCopy` instead of persisting the user's current locale.
    public var userMessage: String {
        switch self {
        case .dnsFailure: return "The system resolver could not resolve this hostname."
        case .dnsTimeout: return "DNS resolution exceeded its time limit."
        case .tcpFailure: return "A TCP connection could not be established."
        case .tcpTimeout: return "The TCP connection exceeded its time limit."
        case .tlsFailure: return "The secure connection could not be established."
        case .tlsCertificate: return "The server certificate is untrusted or does not match the hostname."
        case .tlsTimeout: return "The TLS handshake exceeded its time limit."
        case .httpFailure: return "The server closed the connection or an HTTP I/O error occurred."
        case .httpProtocol: return "The server returned an invalid or unsupported HTTP response."
        case .httpTimeout: return "Waiting for HTTP response headers exceeded its time limit."
        case .bodyTooLarge: return "The response body exceeds the configured measurement limit."
        case .bodyTimeout: return "Reading the bounded response body exceeded its time limit."
        case .bodyFailure: return "The response body ended unexpectedly or could not be read."
        case .totalTimeout: return "The measurement exceeded its overall time limit."
        }
    }

    public var localizationKey: String { "probe.failure.\(rawValue)" }
}

/// The security shape of an unfollowed redirect, computed from the response's
/// `Location` header and the measured request's origin.
public enum RedirectKind: String, Codable, Hashable, Sendable {
    case sameOrigin = "same_origin"
    case crossOrigin = "cross_origin"
    /// https -> http: the location is unencrypted.
    case downgrade
    /// http -> https: the location upgrades transport.
    case upgrade
    /// Relative, non-HTTP(S), or unparsable location; no safe origin recorded.
    case unresolved

    public var wireName: String { rawValue }
}

/// A redirect destination reduced to `scheme://authority`. Path, query,
/// fragment and userinfo are dropped so redirect tokens and credentials are
/// never persisted.
public struct Redirect: Equatable, Sendable {
    public var target: String?
    public var kind: RedirectKind

    public init(target: String?, kind: RedirectKind) {
        self.target = target
        self.kind = kind
    }
}

public enum Outcome: String, Codable, Hashable, Sendable {
    case success = "SUCCESS"
    case failure = "FAILURE"

    public var isSuccess: Bool { self == .success }
}

/// Persistable metadata only: no response body, cookies, authorization,
/// request headers, or socket streams.
public struct ProbeMeasurement: Identifiable, Equatable, Codable, Sendable {
    public var id: Int64
    public var target: String
    public var startedAtEpochMillis: Int64
    public var outcome: Outcome
    public var totalNanos: Int64
    public var stages: [StageTiming]
    public var resolvedAddress: String?
    public var responseCode: Int?
    public var httpVersion: String?
    public var tlsProtocol: String?
    public var tlsCipherSuite: String?
    public var bodyBytes: Int64?
    public var firstResponseByteNanos: Int64?
    /// Number of interim 1xx responses consumed before the final status.
    public var interimResponses: Int?
    public var redirectTarget: String?
    public var redirectKind: RedirectKind?
    public var failureStage: StageName?
    public var failureCode: FailureKind?
    public var failureMessage: String?
    public var failedStageDurationNanos: Int64?

    public init(
        id: Int64 = 0,
        target: String,
        startedAtEpochMillis: Int64,
        outcome: Outcome,
        totalNanos: Int64,
        stages: [StageTiming],
        resolvedAddress: String? = nil,
        responseCode: Int? = nil,
        httpVersion: String? = nil,
        tlsProtocol: String? = nil,
        tlsCipherSuite: String? = nil,
        bodyBytes: Int64? = nil,
        firstResponseByteNanos: Int64? = nil,
        interimResponses: Int? = nil,
        redirectTarget: String? = nil,
        redirectKind: RedirectKind? = nil,
        failureStage: StageName? = nil,
        failureCode: FailureKind? = nil,
        failureMessage: String? = nil,
        failedStageDurationNanos: Int64? = nil
    ) {
        self.id = id
        self.target = target
        self.startedAtEpochMillis = startedAtEpochMillis
        self.outcome = outcome
        self.totalNanos = totalNanos
        self.stages = stages
        self.resolvedAddress = resolvedAddress
        self.responseCode = responseCode
        self.httpVersion = httpVersion
        self.tlsProtocol = tlsProtocol
        self.tlsCipherSuite = tlsCipherSuite
        self.bodyBytes = bodyBytes
        self.firstResponseByteNanos = firstResponseByteNanos
        self.interimResponses = interimResponses
        self.redirectTarget = redirectTarget
        self.redirectKind = redirectKind
        self.failureStage = failureStage
        self.failureCode = failureCode
        self.failureMessage = failureMessage
        self.failedStageDurationNanos = failedStageDurationNanos
    }

    public func duration(_ stage: StageName) -> Int64? {
        stages.first(where: { $0.stage == stage })?.durationNanos
    }
}

public enum ProbeResult: Equatable, Sendable {
    case success(ProbeMeasurement)
    case failure(ProbeMeasurement)

    public var measurement: ProbeMeasurement {
        switch self {
        case .success(let measurement), .failure(let measurement):
            return measurement
        }
    }
}

/// The application layer depends on this narrow seam, not on the concrete
/// socket engine, so state and UI tests never open a network connection.
public protocol NetworkMeasuring: Sendable {
    func measure(_ target: Target) async throws -> ProbeResult
}

public func formatMilliseconds(_ nanos: Int64) -> String {
    String(
        format: "%.1f ms",
        locale: Locale(identifier: "en_US_POSIX"),
        arguments: [Double(nanos) / 1_000_000.0]
    )
}
