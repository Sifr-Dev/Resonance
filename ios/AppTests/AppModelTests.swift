import XCTest
import ResonanceCore
import ResonanceData
@testable import Resonance

@MainActor
final class AppModelTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("resonance-app-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testValidationErrorDoesNotRecordHistory() async throws {
        let model = try makeModel(probe: StubProbe(result: .success(sampleResult())))
        model.setTarget("ftp://example.com")
        model.run()
        XCTAssertEqual(model.validationError, "Only http:// and https:// URLs are supported.")
        XCTAssertTrue(model.history.isEmpty)
        XCTAssertFalse(model.running)
    }

    func testSuccessfulRunRecordsFailureAndSavesLastTarget() async throws {
        let result = ProbeResult.failure(ProbeMeasurement(
            target: "https://example.com/", startedAtEpochMillis: 5, outcome: .failure,
            totalNanos: 100, stages: [], failureStage: .dns,
            failureCode: .dnsFailure, failureMessage: FailureKind.dnsFailure.userMessage
        ))
        let model = try makeModel(probe: StubProbe(result: .success(result)))
        model.setTarget("https://example.com/")
        model.run()
        await model.waitUntilFinished()

        XCTAssertFalse(model.running)
        XCTAssertNil(model.validationError)
        XCTAssertEqual(model.history.count, 1)
        XCTAssertEqual(model.latest?.failureCode, .dnsFailure)
        XCTAssertEqual(model.latest?.id, 1)
        XCTAssertEqual(model.selectedTab, .measure)
        let saved = await makeSettings().lastTarget()
        XCTAssertEqual(saved, "https://example.com/")
    }

    func testCancellationIsNotRecorded() async throws {
        let model = try makeModel(probe: BlockingProbe())
        model.setTarget("https://example.com/")
        model.run()
        try await Task.sleep(nanoseconds: 100_000_000)
        model.cancel()
        await model.waitUntilFinished()

        XCTAssertFalse(model.running)
        XCTAssertTrue(model.history.isEmpty)
        XCTAssertNil(model.latest)
        XCTAssertEqual(model.message, L10n.toastCancelled)
    }

    func testStartRestoresLastTargetAndHistory() async throws {
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try await history.append(sampleResult().measurement)
        let settings = SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        try await settings.saveLastTarget("https://saved.example/")

        let model = AppModel(
            historyStore: history,
            settingsStore: settings,
            probe: StubProbe(result: .success(sampleResult())),
            exporter: MeasurementExporter(appVersion: "0.1.0")
        )
        await model.start()
        XCTAssertEqual(model.targetInput, "https://saved.example/")
        XCTAssertEqual(model.history.count, 1)
    }

    func testClearRemovesHistoryAndLatest() async throws {
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try await history.append(sampleResult().measurement)
        let model = AppModel(
            historyStore: history,
            settingsStore: makeSettings(),
            probe: StubProbe(result: .success(sampleResult())),
            exporter: MeasurementExporter(appVersion: "0.1.0")
        )
        await model.start()
        model.latest = sampleResult().measurement
        model.clearHistory()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(model.history.isEmpty)
        XCTAssertNil(model.latest)
        XCTAssertEqual(model.message, L10n.toastCleared)
    }

    func testPrepareExportProducesNamedDocument() async throws {
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try await history.append(sampleResult().measurement)
        let model = AppModel(
            historyStore: history,
            settingsStore: makeSettings(),
            probe: StubProbe(result: .success(sampleResult())),
            exporter: MeasurementExporter(appVersion: "0.1.0")
        )
        await model.start()
        model.prepareExport(.jsonl)
        for _ in 0..<50 where model.exportRequest == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let request = try XCTUnwrap(model.exportRequest)
        XCTAssertTrue(request.filename.hasSuffix(".jsonl"))
        XCTAssertEqual(request.count, 1)
        let text = String(data: request.document.data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("\"format\":\"resonance.measurements\""))
    }

    // MARK: - Helpers

    private func makeModel(probe: any NetworkMeasuring) throws -> AppModel {
        AppModel(
            historyStore: HistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            settingsStore: makeSettings(),
            probe: probe,
            exporter: MeasurementExporter(appVersion: "0.1.0")
        )
    }

    private func makeSettings() -> SettingsStore {
        SettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
    }

    private func sampleResult() -> ProbeResult {
        .success(ProbeMeasurement(
            target: "https://example.com/", startedAtEpochMillis: 1, outcome: .success,
            totalNanos: 1_000_000, stages: [StageTiming(stage: .dns, durationNanos: 1)],
            resolvedAddress: "192.0.2.1", responseCode: 200, httpVersion: "1.1", bodyBytes: 0
        ))
    }
}

private struct StubProbe: NetworkMeasuring, @unchecked Sendable {
    let result: Result<ProbeResult, Error>

    func measure(_ target: Target) async throws -> ProbeResult {
        try result.get()
    }
}

private final class BlockingProbe: NetworkMeasuring, @unchecked Sendable {
    func measure(_ target: Target) async throws -> ProbeResult {
        try await Task.sleep(nanoseconds: 30_000_000_000)
        return .success(ProbeMeasurement(
            target: target.normalized, startedAtEpochMillis: 0, outcome: .success,
            totalNanos: 0, stages: []
        ))
    }
}
