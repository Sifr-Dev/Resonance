import XCTest
@testable import ResonanceCore

final class ProbeLoopbackTests: XCTestCase {
    private let loopback = ResolvedAddress(host: "127.0.0.1", family: .ipv4)

    func testRealSocketReportsContentLengthAndMonotonicStages() async throws {
        let request = Locked("")
        let server = try LoopbackServer(
            response: "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nContent-Type: text/plain\r\n\r\nhello",
            onRequest: { request.value = $0 }
        )
        server.start()
        defer { server.stop() }

        let result = try await probe().measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/health?x=1"))
        let measurement = try success(result)
        XCTAssertEqual(measurement.responseCode, 200)
        XCTAssertEqual(measurement.bodyBytes, 5)
        XCTAssertEqual(measurement.httpVersion, "1.1")
        XCTAssertEqual(measurement.resolvedAddress, "127.0.0.1")
        XCTAssertNotNil(measurement.firstResponseByteNanos)
        XCTAssertEqual(measurement.stages.map(\.stage), [.dns, .tcp, .httpHeaders, .httpBody])
        XCTAssertTrue(measurement.stages.allSatisfy { $0.durationNanos >= 0 })
        XCTAssertGreaterThanOrEqual(measurement.totalNanos, measurement.stages.reduce(0) { $0 + $1.durationNanos } - 1_000_000)

        let head = request.value
        XCTAssertTrue(head.contains("GET /health?x=1 HTTP/1.1"))
        XCTAssertTrue(head.contains("Host: 127.0.0.1:\(server.port)"))
        XCTAssertTrue(head.contains("Accept-Encoding: identity"))
        XCTAssertTrue(head.contains("User-Agent: Resonance/0.1"))
    }

    func testChunkedBodyIsCountedWithoutPersistingPayload() async throws {
        let result = try await measure(
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\ntest\r\n3\r\n123\r\n0\r\nX-Trailer: value\r\n\r\n"
        )
        let measurement = try success(result)
        XCTAssertEqual(measurement.bodyBytes, 7)
        XCTAssertNil(measurement.tlsProtocol)
    }

    func testDeclaredOversizedBodyFailsBeforeReadingBody() async throws {
        let result = try await measure(
            "HTTP/1.1 200 OK\r\nContent-Length: 200\r\n\r\n",
            maxBody: 100
        )
        let failure = try failure(result)
        XCTAssertEqual(failure.failureCode, .bodyTooLarge)
        XCTAssertEqual(failure.failureStage, .httpBody)
        XCTAssertEqual(failure.responseCode, 200)
    }

    func testChunkedBodyLargerThanLimitFails() async throws {
        let result = try await measure(
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n65\r\n\(String(repeating: "x", count: 101))\r\n0\r\n\r\n",
            maxBody: 100
        )
        XCTAssertEqual(try failure(result).failureCode, .bodyTooLarge)
    }

    func testTruncatedBodyIsATypedFailure() async throws {
        let result = try await measure("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nab")
        XCTAssertEqual(try failure(result).failureCode, .bodyFailure)
    }

    func testInvalidProtocolAndAmbiguousFramingAreRejected() async throws {
        let responses = [
            "NOT HTTP\r\n\r\n",
            "HTTP/2 200\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab",
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: nope\r\n\r\n",
        ]
        for response in responses {
            let result = try await measure(response)
            XCTAssertEqual(try failure(result).failureCode, .httpProtocol, "response <\(response)>")
        }
    }

    func testHTTPErrorStatusIsStillACompletedNetworkMeasurement() async throws {
        let result = try await measure("HTTP/1.1 503 Unavailable\r\nContent-Length: 0\r\n\r\n")
        XCTAssertEqual(try success(result).responseCode, 503)
    }

    func testEmptyResponseAndDNSErrorAreTyped() async throws {
        let empty = try await measure(nil)
        XCTAssertEqual(try failure(empty).failureCode, .httpFailure)

        let dnsProbe = NetworkProbe(
            resolver: ThrowingResolver(),
            transport: POSIXTCPTransport(),
            config: ProbeConfig()
        )
        let dnsFailure = try await dnsProbe.measure(try TargetParser.parse("http://example.com/"))
        XCTAssertEqual(try failure(dnsFailure).failureCode, .dnsFailure)
    }

    func testDNSTimeoutIsTyped() async throws {
        let dnsProbe = NetworkProbe(
            resolver: SlowResolver(delay: 0.25),
            transport: POSIXTCPTransport(),
            config: ProbeConfig(dnsTimeoutMillis: 25)
        )
        let result = try await dnsProbe.measure(try TargetParser.parse("http://example.com/"))
        XCTAssertEqual(try failure(result).failureCode, .dnsTimeout)
    }

    func testConnectRefusalIsATypedTCPFailure() async throws {
        let server = try LoopbackServer(response: nil)
        let port = server.port
        server.stop()
        let result = try await probe().measure(try TargetParser.parse("http://127.0.0.1:\(port)/"))
        XCTAssertEqual(try failure(result).failureCode, .tcpFailure)
    }

    func testHeaderTimeoutIsBounded() async throws {
        let server = try LoopbackServer(response: "HTTP/1.1 200 OK\r\n\r\n", delayBeforeResponse: 2.0)
        server.start()
        defer { server.stop() }
        let prober = probe(config: ProbeConfig(headersTimeoutMillis: 100, totalTimeoutMillis: 2_000))
        let result = try await prober.measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/"))
        XCTAssertEqual(try failure(result).failureCode, .httpTimeout)
    }

    func testTotalTimeoutDominatesASlowStage() async throws {
        let server = try LoopbackServer(response: "HTTP/1.1 200 OK\r\n\r\n", delayBeforeResponse: 2.0)
        server.start()
        defer { server.stop() }
        let prober = probe(config: ProbeConfig(headersTimeoutMillis: 10_000, totalTimeoutMillis: 100))
        let result = try await prober.measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/"))
        XCTAssertEqual(try failure(result).failureCode, .totalTimeout)
    }

    func testCancelledBlockedBodyIsNotConvertedToFailure() async throws {
        let server = try LoopbackServer { descriptor in
            _ = LoopbackServer.readRequestHead(descriptor)
            LoopbackServer.writeAll(descriptor, "HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\npartial")
            Thread.sleep(forTimeInterval: 2.0)
        }
        server.start()
        defer { server.stop() }
        let task = Task {
            try await probe().measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/"))
        }
        try await Task.sleep(nanoseconds: 250_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected: cancellation is not a measurement.
        }
    }

    func testEarlyHintsBeforeFinalStatusRecordsTheFinalStatus() async throws {
        let result = try await measure(
            "HTTP/1.1 103 Early Hints\r\nLink: </style.css>; rel=preload\r\n\r\n" +
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
        )
        let measurement = try success(result)
        XCTAssertEqual(measurement.responseCode, 200)
        XCTAssertEqual(measurement.bodyBytes, 2)
        XCTAssertEqual(measurement.interimResponses, 1)
        XCTAssertEqual(measurement.httpVersion, "1.1")
    }

    func testContinueBeforeNoContentRecordsTheFinalStatus() async throws {
        let measurement = try success(try await measure("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 204 No Content\r\n\r\n"))
        XCTAssertEqual(measurement.responseCode, 204)
        XCTAssertEqual(measurement.bodyBytes, 0)
        XCTAssertEqual(measurement.interimResponses, 1)
    }

    func testSeveralInterimResponsesAreCountedInOrder() async throws {
        let response =
            "HTTP/1.1 100 Continue\r\n\r\n" +
            "HTTP/1.1 103 Early Hints\r\n\r\n" +
            "HTTP/1.1 103 Early Hints\r\n\r\n" +
            "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n"
        let measurement = try success(try await measure(response))
        XCTAssertEqual(measurement.responseCode, 404)
        XCTAssertEqual(measurement.interimResponses, 3)
    }

    func testNoInterimResponsesReportsZeroRatherThanNil() async throws {
        let measurement = try success(try await measure("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n"))
        XCTAssertEqual(measurement.interimResponses, 0)
        XCTAssertNil(measurement.redirectKind)
    }

    func testSwitchingProtocolsIsATypedProtocolFailure() async throws {
        let result = try await measure("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
        let failed = try failure(result)
        XCTAssertEqual(failed.failureCode, .httpProtocol)
        XCTAssertEqual(failed.failureStage, .httpHeaders)
        XCTAssertNil(failed.responseCode)
    }

    func testUnboundedInterimResponsesAreRejected() async throws {
        let result = try await measure(String(repeating: "HTTP/1.1 103 Early Hints\r\n\r\n", count: 12) + "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n")
        let failed = try failure(result)
        XCTAssertEqual(failed.failureCode, .httpProtocol)
        XCTAssertEqual(failed.failureStage, .httpHeaders)
    }

    func testInterimOnlyThenEOFIsAnHTTPFailure() async throws {
        let result = try await measure("HTTP/1.1 103 Early Hints\r\n\r\n")
        XCTAssertEqual(try failure(result).failureCode, .httpFailure)
    }

    func testHeaderTimingCoversTheWholeInterimExchange() async throws {
        let server = try LoopbackServer { descriptor in
            _ = LoopbackServer.readRequestHead(descriptor)
            LoopbackServer.writeAll(descriptor, "HTTP/1.1 103 Early Hints\r\n\r\n")
            Thread.sleep(forTimeInterval: 0.15)
            LoopbackServer.writeAll(descriptor, "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n")
        }
        server.start()
        defer { server.stop() }
        let measurement = try success(try await probe().measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/")))
        XCTAssertGreaterThanOrEqual(measurement.duration(.httpHeaders) ?? 0, 140_000_000)
    }

    // MARK: - Redirect boundary

    func testSameOriginRedirectIsClassifiedWithoutFollowingIt() async throws {
        let server = try LoopbackServer(response: "HTTP/1.1 302 Found\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n")
        server.start()
        defer { server.stop() }
        let measurement = try success(try await probe().measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/")))
        XCTAssertEqual(measurement.responseCode, 302)
        XCTAssertEqual(measurement.redirectKind, .sameOrigin)
        XCTAssertEqual(measurement.redirectTarget, "http://127.0.0.1:\(server.port)")
        XCTAssertEqual(measurement.bodyBytes, 0)
        XCTAssertEqual(measurement.stages.map(\.stage), [.dns, .tcp, .httpHeaders, .httpBody])
    }

    func testCrossOriginRedirectRecordsOnlyTheOrigin() async throws {
        let result = try await measure(
            "HTTP/1.1 301 Moved Permanently\r\nLocation: https://other.example/landing?token=secret#frag\r\nContent-Length: 0\r\n\r\n"
        )
        let measurement = try success(result)
        XCTAssertEqual(measurement.redirectKind, .upgrade)
        XCTAssertEqual(measurement.redirectTarget, "https://other.example")
        let target = try XCTUnwrap(measurement.redirectTarget)
        XCTAssertFalse(target.contains("secret"))
        XCTAssertFalse(target.contains("/landing"))
    }

    func testNonRedirectStatusesCarryNoBoundary() async throws {
        for status in ["200 OK", "404 Not Found"] {
            let result = try await measure("HTTP/1.1 \(status)\r\nContent-Length: 0\r\n\r\n")
            let measurement = try success(result)
            XCTAssertNil(measurement.redirectKind, status)
            XCTAssertNil(measurement.redirectTarget, status)
        }
    }

    func testRedirectStatusWithoutLocationIsNotClassified() async throws {
        let measurement = try success(try await measure("HTTP/1.1 307 Temporary Redirect\r\nContent-Length: 0\r\n\r\n"))
        XCTAssertEqual(measurement.responseCode, 307)
        XCTAssertNil(measurement.redirectTarget)
        XCTAssertNil(measurement.redirectKind)
    }

    func testRedirectIsRecordedEvenWhenTheBodyReadFails() async throws {
        let result = try await measure(
            "HTTP/1.1 301 Moved Permanently\r\nLocation: https://elsewhere.example/x\r\nContent-Length: 100\r\n\r\nshort"
        )
        let failed = try failure(result)
        XCTAssertEqual(failed.failureCode, .bodyFailure)
        XCTAssertEqual(failed.redirectKind, .upgrade)
        XCTAssertEqual(failed.redirectTarget, "https://elsewhere.example")
        XCTAssertEqual(failed.responseCode, 301)
    }

    func testLocationOnANonRedirectStatusIsIgnored() async throws {
        let measurement = try success(try await measure(
            "HTTP/1.1 200 OK\r\nLocation: https://elsewhere.example/x\r\nContent-Length: 0\r\n\r\n"
        ))
        XCTAssertNil(measurement.redirectKind)
        XCTAssertNil(measurement.redirectTarget)
    }

    func testRepeatedLocationHeadersDoNotRewriteTheBoundary() async throws {
        let result = try await measure(
            "HTTP/1.1 302 Found\r\nLocation: https://first.example/\r\nLocation: http://second.example/\r\nContent-Length: 0\r\n\r\n"
        )
        let measurement = try success(result)
        XCTAssertEqual(measurement.redirectKind, .upgrade)
        XCTAssertEqual(measurement.redirectTarget, "https://first.example")
    }

    // MARK: - Helpers

    private func probe(config: ProbeConfig = ProbeConfig()) -> NetworkProbe {
        NetworkProbe(
            resolver: StaticResolver(addresses: [loopback]),
            transport: POSIXTCPTransport(),
            config: config
        )
    }

    private func measure(_ response: String?, maxBody: Int = 65_536) async throws -> ProbeResult {
        let server = try LoopbackServer(response: response)
        server.start()
        defer { server.stop() }
        return try await probe(config: ProbeConfig(maxBodyBytes: maxBody))
            .measure(try TargetParser.parse("http://127.0.0.1:\(server.port)/"))
    }

    private func success(_ result: ProbeResult) throws -> ProbeMeasurement {
        guard case .success(let measurement) = result else {
            XCTFail("Expected success, got \(result.measurement.failureCode?.wireName ?? "failure")")
            throw TestFailure.expectedSuccess
        }
        return measurement
    }

    private func failure(_ result: ProbeResult) throws -> ProbeMeasurement {
        guard case .failure(let measurement) = result else {
            XCTFail("Expected failure, got HTTP \(result.measurement.responseCode ?? 0)")
            throw TestFailure.expectedFailure
        }
        return measurement
    }
}

private enum TestFailure: Error {
    case expectedSuccess
    case expectedFailure
}

private struct ThrowingResolver: HostResolver {
    func resolve(host: String) throws -> [ResolvedAddress] {
        throw HostResolverError("resolver offline")
    }
}

private struct SlowResolver: HostResolver {
    let delay: TimeInterval

    func resolve(host: String) throws -> [ResolvedAddress] {
        Thread.sleep(forTimeInterval: delay)
        return [ResolvedAddress(host: "127.0.0.1", family: .ipv4)]
    }
}

final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        self.storage = value
    }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}
