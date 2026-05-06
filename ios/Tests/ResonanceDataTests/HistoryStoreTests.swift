import XCTest
@testable import ResonanceCore
import ResonanceData

final class HistoryStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("resonance-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSuccessfulAndFailedMeasurementsRoundTrip() async throws {
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let success = ProbeMeasurement(
            target: "https://example.com/", startedAtEpochMillis: 2, outcome: .success,
            totalNanos: 50, stages: [
                StageTiming(stage: .dns, durationNanos: 1),
                StageTiming(stage: .tcp, durationNanos: 2),
                StageTiming(stage: .tls, durationNanos: 3),
                StageTiming(stage: .httpHeaders, durationNanos: 4),
                StageTiming(stage: .httpBody, durationNanos: 5),
            ],
            resolvedAddress: "192.0.2.1", responseCode: 200, httpVersion: "1.1",
            tlsProtocol: "TLSv1.3", tlsCipherSuite: "TLS_AES_128_GCM_SHA256", bodyBytes: 12,
            firstResponseByteNanos: 30
        )
        let failed = ProbeMeasurement(
            target: "http://example.com/", startedAtEpochMillis: 1, outcome: .failure,
            totalNanos: 10, stages: [StageTiming(stage: .dns, durationNanos: 3)],
            failureStage: .dns, failureCode: .dnsFailure, failureMessage: "Not found"
        )
        let storedSuccess = try await store.append(success)
        let storedFailure = try await store.append(failed)
        XCTAssertEqual(storedSuccess.id, 1)
        XCTAssertEqual(storedFailure.id, 2)

        let rows = await store.all()
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].target, "https://example.com/")
        XCTAssertEqual(rows[0].outcome, .success)
        XCTAssertEqual(rows[0].bodyBytes, 12)
        XCTAssertEqual(rows[1].failureCode, .dnsFailure)

        let reopened = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let reopenedRows = await reopened.all()
        XCTAssertEqual(reopenedRows, rows)
    }

    func testAtomicRetentionRemovesOldestRows() async throws {
        XCTAssertEqual(HistoryStore.maxEntries, 2_000)
        let limit = 10
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"), maxEntries: limit)
        for index in 0..<(limit + 3) {
            try await store.append(ProbeMeasurement(
                target: "http://example.com/\(index)", startedAtEpochMillis: Int64(index),
                outcome: .success, totalNanos: 1, stages: []
            ))
        }
        let count = await store.count()
        XCTAssertEqual(count, limit)
        let rows = await store.all()
        XCTAssertTrue(rows.allSatisfy { $0.startedAtEpochMillis >= 3 })
        XCTAssertEqual(rows.first?.startedAtEpochMillis, Int64(limit + 2))
    }

    func testClearDeletesOnlyLocalHistory() async throws {
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try await store.append(ProbeMeasurement(
            target: "https://example.com/", startedAtEpochMillis: 2, outcome: .failure,
            totalNanos: 0, stages: [], failureStage: .dns,
            failureCode: .dnsTimeout, failureMessage: "Timeout"
        ))
        try await store.clear()
        let remaining = await store.all()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testSettingsPersistOnlyLastTarget() async throws {
        let url = directory.appendingPathComponent("settings.json")
        let store = SettingsStore(fileURL: url)
        let initial = await store.lastTarget()
        XCTAssertEqual(initial, "")
        try await store.saveLastTarget("https://example.com/a")
        let reopened = SettingsStore(fileURL: url)
        let restored = await reopened.lastTarget()
        XCTAssertEqual(restored, "https://example.com/a")
    }

    func testCorruptFileStartsEmptyRatherThanCrashing() async throws {
        let url = directory.appendingPathComponent("history.json")
        try Data("not json".utf8).write(to: url)
        let store = HistoryStore(fileURL: url)
        let rows = await store.all()
        XCTAssertTrue(rows.isEmpty)
    }

    func testMeasurementCodableRoundTripKeepsEveryField() throws {
        let original = ProbeMeasurement(
            id: 3, target: "http://example.com/", startedAtEpochMillis: 123,
            outcome: .failure, totalNanos: 4_321,
            stages: [StageTiming(stage: .dns, durationNanos: 21), StageTiming(stage: .tcp, durationNanos: 4_300)],
            resolvedAddress: "127.0.0.1", responseCode: 301, httpVersion: "1.1",
            tlsProtocol: nil, tlsCipherSuite: nil, bodyBytes: nil, firstResponseByteNanos: 2,
            interimResponses: 1, redirectTarget: "https://example.com", redirectKind: .upgrade,
            failureStage: .tcp, failureCode: .tcpFailure, failureMessage: "Connection refused",
            failedStageDurationNanos: 4_300
        )
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(ProbeMeasurement.self, from: data), original)
    }
}
