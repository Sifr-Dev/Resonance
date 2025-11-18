import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct StageFailure: Error {
    let kind: FailureKind
    let stage: StageName
    let durationNanos: Int64
}

/// One-shot, user-initiated HTTP(S) measurement. Deliberately not URLSession:
/// stage boundaries are explicit, TLS uses the platform trust store with SNI
/// and hostname verification, redirects are never followed, and the response
/// body is counted and discarded instead of being delivered to the UI.
public final class NetworkProbe: NetworkMeasuring, @unchecked Sendable {
    private let resolver: any HostResolver
    private let transport: any ProbeTransport
    private let config: ProbeConfig
    private let clock: any ProbeClock

    public init(
        resolver: any HostResolver = SystemHostResolver(),
        transport: any ProbeTransport = POSIXTCPTransport(),
        config: ProbeConfig = ProbeConfig(),
        clock: any ProbeClock = SystemMonotonicClock()
    ) {
        self.resolver = resolver
        self.transport = transport
        self.config = config
        self.clock = clock
    }

    public func measure(_ target: Target) async throws -> ProbeResult {
        let record = ProbeConnectionRecord()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let result = try self.measureSync(target, record: record)
                        if record.isCancelled {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(returning: result)
                        }
                    } catch {
                        if record.isCancelled || error is CancellationError {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(throwing: error)
                        }
                    }
                }
            }
        } onCancel: {
            record.cancel()
        }
    }

    private func measureSync(_ target: Target, record: ProbeConnectionRecord) throws -> ProbeResult {
        let started = clock.nowNanos()
        let wallClock = Int64((Date().timeIntervalSince1970 * 1_000).rounded())
        let totalNanos = Int64(config.totalTimeoutMillis) * 1_000_000
        var timings: [StageTiming] = []
        var address: ResolvedAddress?
        var response: HTTPResponseHead?
        var tlsInfo: TLSInfo?
        var firstByte: Int64?
        var interimCount: Int?
        var redirect: Redirect?
        var currentStage: StageName = .dns
        var connection: (any ProbeConnection)?
        defer {
            connection?.close()
            record.clearConnection()
        }

        func remainingTotalMillis() -> Int {
            max(1, Int((totalNanos - (clock.nowNanos() - started)) / 1_000_000))
        }

        func stageTimeout(_ limit: Int) -> Int {
            max(1, min(limit, remainingTotalMillis()))
        }

        func elapsedSince(_ stamp: Int64) -> Int64 {
            max(0, clock.nowNanos() - stamp)
        }

        func totalExceeded() -> Bool {
            // A stage timeout capped by the total deadline can fire a few
            // microseconds before the nominal instant; treat that as the
            // overall limit, as android's outer withTimeout does.
            clock.nowNanos() - started >= totalNanos - 5_000_000
        }

        func stage<T>(
            _ name: StageName,
            failure: FailureKind,
            timeout: FailureKind,
            _ block: () throws -> T
        ) throws -> T {
            let stamp = clock.nowNanos()
            do {
                let value = try block()
                timings.append(StageTiming(stage: name, durationNanos: elapsedSince(stamp)))
                return value
            } catch let error as StageFailure {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as ProbeTimeoutError {
                let duration = elapsedSince(stamp)
                throw StageFailure(kind: totalExceeded() ? .totalTimeout : timeout, stage: name, durationNanos: duration)
            } catch let error as ProbeIOError {
                let duration = elapsedSince(stamp)
                if error == .timeout {
                    throw StageFailure(kind: totalExceeded() ? .totalTimeout : timeout, stage: name, durationNanos: duration)
                }
                throw StageFailure(kind: totalExceeded() ? .totalTimeout : failure, stage: name, durationNanos: duration)
            } catch let error as TLSFailure {
                let duration = elapsedSince(stamp)
                let kind: FailureKind
                if case .certificate = error {
                    kind = .tlsCertificate
                } else {
                    kind = failure
                }
                throw StageFailure(kind: totalExceeded() ? .totalTimeout : kind, stage: name, durationNanos: duration)
            } catch let error as HTTPProtocolError {
                throw StageFailure(kind: .httpProtocol, stage: name, durationNanos: elapsedSince(stamp))
            } catch let error as BodyLimitError {
                throw StageFailure(kind: .bodyTooLarge, stage: name, durationNanos: elapsedSince(stamp))
            } catch {
                throw StageFailure(
                    kind: totalExceeded() ? .totalTimeout : failure,
                    stage: name,
                    durationNanos: elapsedSince(stamp)
                )
            }
        }

        do {
            try record.checkCancellation()

            currentStage = .dns
            let addresses = try stage(.dns, failure: .dnsFailure, timeout: .dnsTimeout) {
                try resolveWithTimeout(resolver, host: target.host, timeoutMillis: stageTimeout(config.dnsTimeoutMillis))
            }
            guard let first = addresses.first else {
                throw HostResolverError("No addresses returned")
            }
            address = first

            currentStage = .tcp
            try record.checkCancellation()
            let tcp = try stage(.tcp, failure: .tcpFailure, timeout: .tcpTimeout) {
                try transport.connectTCP(
                    address: first,
                    port: UInt16(target.port),
                    timeoutMillis: stageTimeout(config.connectTimeoutMillis)
                )
            }
            connection = tcp
            record.setConnection(tcp)

            var activeConnection = tcp
            if target.isTLS {
                currentStage = .tls
                try record.checkCancellation()
                let upgraded = try stage(.tls, failure: .tlsFailure, timeout: .tlsTimeout) {
                    try transport.upgradeTLS(
                        tcp,
                        serverName: target.host,
                        timeoutMillis: stageTimeout(config.tlsTimeoutMillis)
                    )
                }
                activeConnection = upgraded.connection
                connection = upgraded.connection
                record.setConnection(upgraded.connection)
                tlsInfo = upgraded.info
            }

            // The request write is not its own stage. Android attributes a write
            // failure to the header stage, and so does this implementation.
            currentStage = .httpHeaders
            try record.checkCancellation()
            let request = encodeRequest(target)
            let writeStamp = clock.nowNanos()
            do {
                try activeConnection.write(request, timeoutMillis: stageTimeout(config.headersTimeoutMillis))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw StageFailure(
                    kind: totalExceeded() ? .totalTimeout : .httpFailure,
                    stage: .httpHeaders,
                    durationNanos: elapsedSince(writeStamp)
                )
            }

            var firstByteReported = false
            let buffered = BufferedConnection(connection: activeConnection) {
                if !firstByteReported {
                    firstByteReported = true
                    firstByte = elapsedSince(started)
                }
            }

            let finalHead = try stage(.httpHeaders, failure: .httpFailure, timeout: .httpTimeout) {
                try buffered.readFinalResponseHead(config: config) {
                    stageTimeout(config.headersTimeoutMillis)
                }
            }
            response = finalHead.response
            interimCount = finalHead.interimCount
            if let location = finalHead.response.location, RedirectClassifier.isRedirect(finalHead.response.code) {
                redirect = RedirectClassifier.classify(origin: target, location: location)
            }

            currentStage = .httpBody
            try record.checkCancellation()
            let bodyBytes = try stage(.httpBody, failure: .bodyFailure, timeout: .bodyTimeout) {
                try buffered.readBody(finalHead.response, limit: config.maxBodyBytes) {
                    stageTimeout(config.bodyTimeoutMillis)
                }
            }

            if totalExceeded() {
                throw StageFailure(kind: .totalTimeout, stage: .httpBody, durationNanos: elapsedSince(started))
            }
            try record.checkCancellation()

            return .success(ProbeMeasurement(
                target: target.normalized,
                startedAtEpochMillis: wallClock,
                outcome: .success,
                totalNanos: elapsedSince(started),
                stages: timings,
                resolvedAddress: address?.host,
                responseCode: response?.code,
                httpVersion: response?.version,
                tlsProtocol: tlsInfo?.protocolName,
                tlsCipherSuite: tlsInfo?.cipherSuite,
                bodyBytes: bodyBytes,
                firstResponseByteNanos: firstByte,
                interimResponses: interimCount ?? 0,
                redirectTarget: redirect?.target,
                redirectKind: redirect?.kind
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as StageFailure {
            return .failure(ProbeMeasurement(
                target: target.normalized,
                startedAtEpochMillis: wallClock,
                outcome: .failure,
                totalNanos: elapsedSince(started),
                stages: timings,
                resolvedAddress: address?.host,
                responseCode: response?.code,
                httpVersion: response?.version,
                tlsProtocol: tlsInfo?.protocolName,
                tlsCipherSuite: tlsInfo?.cipherSuite,
                bodyBytes: nil,
                firstResponseByteNanos: firstByte,
                interimResponses: interimCount,
                redirectTarget: redirect?.target,
                redirectKind: redirect?.kind,
                failureStage: failure.stage,
                failureCode: failure.kind,
                failureMessage: failure.kind.userMessage,
                failedStageDurationNanos: failure.durationNanos
            ))
        } catch {
            if record.isCancelled { throw CancellationError() }
            return .failure(ProbeMeasurement(
                target: target.normalized,
                startedAtEpochMillis: wallClock,
                outcome: .failure,
                totalNanos: elapsedSince(started),
                stages: timings,
                resolvedAddress: address?.host,
                responseCode: response?.code,
                httpVersion: response?.version,
                tlsProtocol: tlsInfo?.protocolName,
                tlsCipherSuite: tlsInfo?.cipherSuite,
                bodyBytes: nil,
                firstResponseByteNanos: firstByte,
                interimResponses: interimCount,
                redirectTarget: redirect?.target,
                redirectKind: redirect?.kind,
                failureStage: currentStage,
                failureCode: totalExceeded() ? .totalTimeout : .httpFailure,
                failureMessage: (totalExceeded() ? FailureKind.totalTimeout : .httpFailure).userMessage,
                failedStageDurationNanos: elapsedSince(started)
            ))
        }
    }

    private func encodeRequest(_ target: Target) -> Data {
        var text = ""
        text += "GET \(target.pathAndQuery) HTTP/1.1\r\n"
        text += "Host: \(target.authority)\r\n"
        text += "User-Agent: \(config.userAgent)\r\n"
        text += "Accept: */*\r\n"
        text += "Accept-Encoding: identity\r\n"
        text += "Connection: close\r\n\r\n"
        return Data(text.data(using: .ascii, allowLossyConversion: true) ?? Data())
    }
}
