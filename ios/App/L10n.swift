import Foundation
import SwiftUI
import ResonanceCore

/// Every user-facing string is keyed here and resolved from
/// `Localizable.strings` (English and Arabic). Technical values such as wire
/// stage names and URLs use `Text(verbatim:)` so they are never translated.
enum L10n {
    static func string(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    static var appTitle: LocalizedStringKey { LocalizedStringKey("app.title") }
    static var appSubtitle: LocalizedStringKey { LocalizedStringKey("app.subtitle") }
    static var measureTab: LocalizedStringKey { LocalizedStringKey("tab.measure") }
    static var historyTab: LocalizedStringKey { LocalizedStringKey("tab.history") }

    static var measureTitle: LocalizedStringKey { LocalizedStringKey("measure.title") }
    static var measureDescription: LocalizedStringKey { LocalizedStringKey("measure.description") }
    static var urlLabel: LocalizedStringKey { LocalizedStringKey("measure.url_label") }
    static var urlPlaceholder: LocalizedStringKey { LocalizedStringKey("measure.url_placeholder") }
    static var urlHint: LocalizedStringKey { LocalizedStringKey("measure.url_hint") }
    static var runMeasurement: LocalizedStringKey { LocalizedStringKey("measure.run") }
    static var cancelMeasurement: LocalizedStringKey { LocalizedStringKey("measure.cancel") }
    static var runningTitle: LocalizedStringKey { LocalizedStringKey("measure.running_title") }
    static var runningDetail: LocalizedStringKey { LocalizedStringKey("measure.running_detail") }
    static var emptyTitle: LocalizedStringKey { LocalizedStringKey("measure.empty_title") }
    static var emptyBody: LocalizedStringKey { LocalizedStringKey("measure.empty_body") }
    static var footer: LocalizedStringKey { LocalizedStringKey("measure.footer") }
    static var failed: LocalizedStringKey { LocalizedStringKey("measure.failed") }
    static var resolvedAddress: LocalizedStringKey { LocalizedStringKey("measure.details.resolved_address") }
    static var firstResponseByte: LocalizedStringKey { LocalizedStringKey("measure.details.first_byte") }
    static var protocolLabel: LocalizedStringKey { LocalizedStringKey("measure.details.protocol") }
    static var interimLabel: LocalizedStringKey { LocalizedStringKey("measure.details.interim") }
    static var redirectBoundary: LocalizedStringKey { LocalizedStringKey("measure.details.redirect_boundary") }
    static var tlsProtocol: LocalizedStringKey { LocalizedStringKey("measure.details.tls_protocol") }
    static var tlsCipher: LocalizedStringKey { LocalizedStringKey("measure.details.tls_cipher") }
    static var bodyBytesDiscarded: LocalizedStringKey { LocalizedStringKey("measure.details.body_bytes") }

    static var historyTitle: LocalizedStringKey { LocalizedStringKey("history.title") }
    static var exportJSONL: LocalizedStringKey { LocalizedStringKey("history.export_jsonl") }
    static var exportCSV: LocalizedStringKey { LocalizedStringKey("history.export_csv") }
    static var clearHistory: LocalizedStringKey { LocalizedStringKey("history.clear") }
    static var historyEmpty: LocalizedStringKey { LocalizedStringKey("history.empty") }
    static var clearTitle: LocalizedStringKey { LocalizedStringKey("history.clear_title") }
    static var clearBody: LocalizedStringKey { LocalizedStringKey("history.clear_body") }
    static var clearConfirm: LocalizedStringKey { LocalizedStringKey("history.clear_confirm") }
    static var clearKeep: LocalizedStringKey { LocalizedStringKey("history.clear_keep") }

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
