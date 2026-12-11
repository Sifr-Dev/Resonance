import XCTest
@testable import ResonanceCore

final class MeasurementExporterTests: XCTestCase {
    private let measurement = ProbeMeasurement(
        id: 42,
        target: "https://example.com/a?b=\"quoted\",x=1",
        startedAtEpochMillis: 0,
        outcome: .success,
        totalNanos: 50,
        stages: [
            StageTiming(stage: .dns, durationNanos: 10),
            StageTiming(stage: .tcp, durationNanos: 10),
            StageTiming(stage: .tls, durationNanos: 10),
            StageTiming(stage: .httpHeaders, durationNanos: 10),
            StageTiming(stage: .httpBody, durationNanos: 10),
        ],
        responseCode: 200,
        httpVersion: "1.1",
        bodyBytes: 3
    )

    func testJSONLIsVersionedAndIncludesEnvelopeAndMeasurement() throws {
        let data = MeasurementExporter(appVersion: "0.1.0").export(
            [measurement], format: .jsonl, exportedAtEpochMillis: 0
        )
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        XCTAssertEqual(lines.count, 2)
        let envelope = try jsonObject(lines[0])
        XCTAssertEqual(envelope["format"] as? String, "resonance.measurements")
        XCTAssertEqual(envelope["version"] as? Int, exportVersion)
        XCTAssertEqual(envelope["exported_at"] as? String, "1970-01-01T00:00:00Z")
        let record = try jsonObject(lines[1])
        XCTAssertEqual(record["schema_version"] as? Int, exportVersion)
        XCTAssertEqual(record["id"] as? Int64, 42)
        XCTAssertEqual(record["target"] as? String, measurement.target)
        XCTAssertEqual(record["dns_ns"] as? Int64, 10)
        XCTAssertNil(record["response_body"])
        XCTAssertNil(record["headers"])
    }

    func testCSVQuotesCommasQuotesNewlinesAndIncludesFailures() throws {
        var failed = measurement
        failed.outcome = .failure
        failed.responseCode = nil
        failed.failureStage = .dns
        failed.failureCode = .dnsFailure
        failed.failureMessage = "line one\nline \"two\", failed"
        let data = MeasurementExporter(appVersion: "0.1.0").export([failed], format: .csv)
        let csv = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(csv.contains("\r\n"))
        XCTAssertTrue(csv.contains("\"https://example.com/a?b=\"\"quoted\"\",x=1\""))
        XCTAssertTrue(csv.contains("\"line one\nline \"\"two\"\", failed\""))
        XCTAssertFalse(csv.contains("2,2"))
    }

    func testRedirectBoundaryExportsAtSchemaTwoWithSanitizedOrigin() throws {
        var redirected = measurement
        redirected.target = "http://127.0.0.1/"
        redirected.responseCode = 301
        redirected.redirectKind = .downgrade
        redirected.redirectTarget = "http://insecure.example"
        redirected.interimResponses = 1
        let exporter = MeasurementExporter(appVersion: "0.1.0")

        let jsonData = exporter.export([redirected], format: .jsonl, exportedAtEpochMillis: 0)
        let jsonText = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
        let jsonLine = try XCTUnwrap(jsonText.split(separator: "\n").dropFirst().first.map(String.init))
        let record = try jsonObject(jsonLine)
        XCTAssertEqual(record["schema_version"] as? Int, exportVersion)
        XCTAssertEqual(record["redirect_target"] as? String, "http://insecure.example")
        XCTAssertEqual(record["redirect_kind"] as? String, "downgrade")
        XCTAssertEqual(record["interim_responses"] as? Int, 1)

        let csvData = exporter.export([redirected], format: .csv)
        let csvText = try XCTUnwrap(String(data: csvData, encoding: .utf8))
        let lines = csvText.components(separatedBy: "\r\n")
        let columns = lines[0].split(separator: ",").map(String.init)
        let values = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let redirectIndex = try XCTUnwrap(columns.firstIndex(of: "redirect_target"))
        XCTAssertEqual(columns[redirectIndex - 1], "interim_responses")
        XCTAssertEqual(values[redirectIndex], "http://insecure.example")
        XCTAssertEqual(values[try XCTUnwrap(columns.firstIndex(of: "redirect_kind"))], "downgrade")
    }

    func testEmptyExportsRetainSchema() throws {
        let exporter = MeasurementExporter(appVersion: "0.1.0")
        let jsonData = exporter.export([], format: .jsonl, exportedAtEpochMillis: 0)
        let csvData = exporter.export([], format: .csv)
        let jsonText = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
        XCTAssertEqual(jsonText.split(separator: "\n").count, 1)
        XCTAssertTrue(try XCTUnwrap(String(data: csvData, encoding: .utf8)).hasPrefix("schema_version,record_id,target"))
    }

    func testExportDateKeepsMillisecondsOnlyWhenNeeded() throws {
        var value = measurement
        value.startedAtEpochMillis = 1_700_000_000_123
        let data = MeasurementExporter(appVersion: "0.1.0").export([value], format: .jsonl, exportedAtEpochMillis: 0)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("2023-11-14T22:13:20.123Z"))
    }

    private func jsonObject(_ text: String) throws -> [String: Any] {
        let data = try XCTUnwrap(text.data(using: .utf8))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
