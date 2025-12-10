import Foundation
import ResonanceCore

/// Every user-facing string is keyed here and resolved from
/// `Localizable.strings` (English and Arabic). Technical values such as wire
/// stage names and URLs use `Text(verbatim:)` so they are never translated.
enum L10n {
    static func string(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    static var appTitle: String { string("app.title") }
    static var appSubtitle: String { string("app.subtitle") }
    static var measureTab: String { string("tab.measure") }
    static var historyTab: String { string("tab.history") }

    static var measureTitle: String { string("measure.title") }
    static var measureDescription: String { string("measure.description") }
    static var urlLabel: String { string("measure.url_label") }
    static var urlPlaceholder: String { string("measure.url_placeholder") }
    static var urlHint: String { string("measure.url_hint") }
    static var runMeasurement: String { string("measure.run") }
    static var cancelMeasurement: String { string("measure.cancel") }
    static var runningTitle: String { string("measure.running_title") }
    static var runningDetail: String { string("measure.running_detail") }
    static var emptyTitle: String { string("measure.empty_title") }
    static var emptyBody: String { string("measure.empty_body") }
    static var footer: String { string("measure.footer") }
    static var failed: String { string("measure.failed") }
    static var resolvedAddress: String { string("measure.details.resolved_address") }
    static var firstResponseByte: String { string("measure.details.first_byte") }
    static var protocolLabel: String { string("measure.details.protocol") }
    static var interimLabel: String { string("measure.details.interim") }
    static var redirectBoundary: String { string("measure.details.redirect_boundary") }
    static var tlsProtocol: String { string("measure.details.tls_protocol") }
    static var tlsCipher: String { string("measure.details.tls_cipher") }
    static var bodyBytesDiscarded: String { string("measure.details.body_bytes") }

    static var historyTitle: String { string("history.title") }
    static var exportJSONL: String { string("history.export_jsonl") }
    static var exportCSV: String { string("history.export_csv") }
    static var clearHistory: String { string("history.clear") }
    static var historyEmpty: String { string("history.empty") }
    static var clearTitle: String { string("history.clear_title") }
    static var clearBody: String { string("history.clear_body") }
    static var clearConfirm: String { string("history.clear_confirm") }
    static var clearKeep: String { string("history.clear_keep") }

    static var toastCancelled: String { string("toast.cancelled") }
    static var toastCleared: String { string("toast.cleared") }
    static var toastPreparingExport: String { string("toast.preparing_export") }
    static var toastExportFailed: String { string("toast.export_failed") }
    static var toastUnexpected: String { string("toast.unexpected") }

    static func httpStatus(_ code: Int) -> String {
        String(format: string("measure.http_status"), code)
    }

    static func stage(_ stage: StageName, _ code: FailureKind) -> String {
        String(format: string("measure.stage_format"), stage.wireName, code.wireName)
    }

    static func redirectNotFollowed(_ target: String) -> String {
        String(format: string("measure.redirect_not_followed"), target)
    }

    static func historyCount(_ count: Int) -> String {
        String(format: string("history.count"), Int64(count))
    }

    static func exported(_ count: Int, _ format: String) -> String {
        String(format: string("toast.exported"), Int64(count), format)
    }

    static func failureMessage(_ kind: FailureKind) -> String {
        NSLocalizedString(kind.localizationKey, value: kind.userMessage, comment: "")
    }

    static func redirectBoundaryLabel(_ kind: RedirectKind) -> String {
        string("redirect.\(kind.wireName)")
    }

    static func formatName(_ format: ExportFormat) -> String {
        format == .jsonl ? "JSONL" : "CSV"
    }
}
