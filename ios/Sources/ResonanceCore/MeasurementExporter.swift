import Foundation

/// Schema 2 adds `interim_responses`, `redirect_target`, and `redirect_kind`.
/// Version 1 readers see a strictly additive change: every pre-existing field
/// keeps its name, type and meaning.
public let exportVersion = 2

public enum ExportFormat: String, CaseIterable, Sendable {
    case jsonl
    case csv

    public var fileExtension: String { rawValue }
    public var mimeType: String {
        switch self {
        case .jsonl: return "application/x-ndjson"
        case .csv: return "text/csv"
        }
    }
}

/// Deterministic, versioned records. Output is generated in memory because a
/// bounded local history is small; response payloads are never present.
public struct MeasurementExporter: Sendable {
    public let appVersion: String

    public init(appVersion: String) {
        self.appVersion = appVersion
    }

    public func export(
        _ measurements: [ProbeMeasurement],
        format: ExportFormat,
        exportedAtEpochMillis: Int64 = Int64((Date().timeIntervalSince1970 * 1_000).rounded())
    ) -> Data {
        switch format {
        case .jsonl:
            return Data(exportJSONL(measurements, exportedAtEpochMillis: exportedAtEpochMillis).utf8)
        case .csv:
            return Data(exportCSV(measurements).utf8)
        }
    }

    private func exportJSONL(_ measurements: [ProbeMeasurement], exportedAtEpochMillis: Int64) -> String {
        var output = ""
        output += "{\"format\":\"resonance.measurements\",\"version\":\(exportVersion),"
        output += "\"app_version\":\(json(appVersion)),"
        output += "\"exported_at\":\(json(isoInstant(exportedAtEpochMillis)))}\n"
        for measurement in measurements {
            var fields: [(String, String)] = []
            fields.append(("type", json("measurement")))
            fields.append(("schema_version", String(exportVersion)))
            fields.append(("id", String(measurement.id)))
            fields.append(("target", json(measurement.target)))
            fields.append(("started_at", json(isoInstant(measurement.startedAtEpochMillis))))
            fields.append(("outcome", json(measurement.outcome.rawValue)))
            fields.append(("total_ns", String(measurement.totalNanos)))
            fields.append(("dns_ns", number(measurement.duration(.dns))))
            fields.append(("tcp_ns", number(measurement.duration(.tcp))))
            fields.append(("tls_ns", number(measurement.duration(.tls))))
            fields.append(("http_headers_ns", number(measurement.duration(.httpHeaders))))
            fields.append(("http_body_ns", number(measurement.duration(.httpBody))))
            fields.append(("resolved_address", nullable(measurement.resolvedAddress)))
            fields.append(("response_code", number(measurement.responseCode)))
            fields.append(("http_version", nullable(measurement.httpVersion)))
            fields.append(("tls_protocol", nullable(measurement.tlsProtocol)))
            fields.append(("tls_cipher_suite", nullable(measurement.tlsCipherSuite)))
            fields.append(("body_bytes", number(measurement.bodyBytes)))
            fields.append(("first_response_byte_ns", number(measurement.firstResponseByteNanos)))
            fields.append(("interim_responses", number(measurement.interimResponses)))
            fields.append(("redirect_target", nullable(measurement.redirectTarget)))
            fields.append(("redirect_kind", nullable(measurement.redirectKind?.wireName)))
            fields.append(("failure_stage", nullable(measurement.failureStage?.wireName)))
            fields.append(("failure_code", nullable(measurement.failureCode?.wireName)))
            fields.append(("failure_message", nullable(measurement.failureMessage)))
            fields.append(("failed_stage_duration_ns", number(measurement.failedStageDurationNanos)))
            output += "{"
            output += fields.map { "\(json($0.0)):\($0.1)" }.joined(separator: ",")
            output += "}\n"
        }
        return output
    }

    private func exportCSV(_ measurements: [ProbeMeasurement]) -> String {
        let columns = [
            "schema_version", "record_id", "target", "started_at_epoch_ms", "outcome", "total_ns",
            "dns_ns", "tcp_ns", "tls_ns", "http_headers_ns", "http_body_ns", "resolved_address",
            "response_code", "http_version", "tls_protocol", "tls_cipher_suite", "body_bytes",
            "first_response_byte_ns", "interim_responses", "redirect_target", "redirect_kind",
            "failure_stage", "failure_code", "failure_message", "failed_stage_duration_ns",
        ]
        var output = columns.joined(separator: ",") + "\r\n"
        for measurement in measurements {
            let fields: [String] = [
                String(exportVersion),
                String(measurement.id),
                measurement.target,
                String(measurement.startedAtEpochMillis),
                measurement.outcome.rawValue,
                String(measurement.totalNanos),
                measurement.duration(.dns).map(String.init) ?? "",
                measurement.duration(.tcp).map(String.init) ?? "",
                measurement.duration(.tls).map(String.init) ?? "",
                measurement.duration(.httpHeaders).map(String.init) ?? "",
                measurement.duration(.httpBody).map(String.init) ?? "",
                measurement.resolvedAddress ?? "",
                measurement.responseCode.map(String.init) ?? "",
                measurement.httpVersion ?? "",
                measurement.tlsProtocol ?? "",
                measurement.tlsCipherSuite ?? "",
                measurement.bodyBytes.map(String.init) ?? "",
                measurement.firstResponseByteNanos.map(String.init) ?? "",
                measurement.interimResponses.map(String.init) ?? "",
                measurement.redirectTarget ?? "",
                measurement.redirectKind?.wireName ?? "",
                measurement.failureStage?.wireName ?? "",
                measurement.failureCode?.wireName ?? "",
                measurement.failureMessage ?? "",
                measurement.failedStageDurationNanos.map(String.init) ?? "",
            ]
            output += fields.map(csv).joined(separator: ",") + "\r\n"
        }
        return output
    }

    private func number<T: BinaryInteger>(_ value: T?) -> String {
        value.map(String.init) ?? "null"
    }

    private func nullable(_ value: String?) -> String {
        value.map(json) ?? "null"
    }

    private func json(_ value: String) -> String {
        var output = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: output += "\\\""
            case 0x5C: output += "\\\\"
            case 0x08: output += "\\b"
            case 0x0C: output += "\\f"
            case 0x0A: output += "\\n"
            case 0x0D: output += "\\r"
            case 0x09: output += "\\t"
            case 0x00..<0x20: output += String(format: "\\u%04x", scalar.value)
            default: output.unicodeScalars.append(scalar)
            }
        }
        output += "\""
        return output
    }

    private func csv(_ value: String) -> String {
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func isoInstant(_ epochMillis: Int64) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let date = Date(timeIntervalSince1970: Double(epochMillis) / 1_000.0)
        let base = formatter.string(from: date)
        var milliseconds = epochMillis % 1_000
        if milliseconds < 0 { milliseconds += 1_000 }
        if milliseconds == 0 { return base + "Z" }
        return String(format: "%@.%03lldZ", base, milliseconds)
    }
}
