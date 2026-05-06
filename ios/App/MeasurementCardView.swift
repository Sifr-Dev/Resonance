import SwiftUI
import ResonanceCore

struct MeasurementCardView: View {
    let measurement: ProbeMeasurement
    let compact: Bool
    @State private var expanded: Bool

    init(measurement: ProbeMeasurement, compact: Bool) {
        self.measurement = measurement
        self.compact = compact
        _expanded = State(initialValue: !compact)
    }

    private var success: Bool { measurement.outcome == .success }

    var body: some View {
        Button {
            expanded.toggle()
        } label: {
            VStack(alignment: .leading, spacing: AppTheme.spacing.small) {
                header
                Text(verbatim: measurement.target)
                    .font(.caption)
                    .foregroundStyle(AppTheme.colors.onSurfaceColor)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if compact {
                    Text(verbatim: Self.timestamp(measurement.startedAtEpochMillis))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                }

                if !success {
                    Text(L10n.failureMessage(measurement.failureCode ?? .httpFailure))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.colors.errorColor)
                    if let stage = measurement.failureStage, let code = measurement.failureCode {
                        Text(verbatim: L10n.stage(stage, code))
                            .font(.caption)
                            .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                    }
                }

                if let kind = measurement.redirectKind {
                    Text(L10n.redirectBoundaryLabel(kind))
                        .font(.caption)
                        .foregroundStyle(kind == .downgrade ? AppTheme.colors.errorColor : AppTheme.colors.onSurfaceVariantColor)
                        .fontWeight(kind == .downgrade ? .semibold : .regular)
                        .accessibilityIdentifier(compact ? "history_redirect_\(measurement.id)" : "result_redirect")
                    if let target = measurement.redirectTarget {
                        Text(L10n.redirectNotFollowed(target))
                            .font(.caption)
                            .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                            .lineLimit(2)
                    }
                }

                if expanded {
                    Divider().overlay(AppTheme.colors.outlineColor)
                    details
                }
            }
            .padding(AppTheme.spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.radii.card, style: .continuous)
                    .fill(AppTheme.colors.surfaceVariantColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.radii.card, style: .continuous)
                    .strokeBorder(AppTheme.colors.outlineColor.opacity(0.55), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.radii.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(compact ? "history_measurement_\(measurement.id)" : "result_status")
        .accessibilityLabel(Text(accessibilitySummary))
        .accessibilityValue(Text(accessibilityDetails))
        .accessibilityHint(Text(L10n.string("measure.card_hint")))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.spacing.small) {
            Text(success ? L10n.httpStatus(measurement.responseCode ?? 0) : L10n.string("measure.failed"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(success ? AppTheme.colors.primaryColor : AppTheme.colors.errorColor)
            Spacer(minLength: 0)
            Text(verbatim: formatMilliseconds(measurement.totalNanos))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(AppTheme.colors.onSurfaceColor)
            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                .font(.caption2)
                .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(StageName.allCases, id: \.self) { stage in
                if let duration = measurement.duration(stage) {
                    TechnicalRow(name: stage.wireName, value: formatMilliseconds(duration))
                }
            }
            if let address = measurement.resolvedAddress {
                TechnicalRow(name: L10n.string("measure.details.resolved_address"), value: address)
            }
            if let firstByte = measurement.firstResponseByteNanos {
                TechnicalRow(name: L10n.string("measure.details.first_byte"), value: formatMilliseconds(firstByte))
            }
            if let version = measurement.httpVersion {
                TechnicalRow(name: L10n.string("measure.details.protocol"), value: "HTTP/\(version)")
            }
            if let interim = measurement.interimResponses, interim > 0 {
                TechnicalRow(name: L10n.string("measure.details.interim"), value: String(interim))
            }
            if let kind = measurement.redirectKind {
                TechnicalRow(name: L10n.string("measure.details.redirect_boundary"), value: kind.wireName)
            }
            if let protocolName = measurement.tlsProtocol {
                TechnicalRow(name: L10n.string("measure.details.tls_protocol"), value: protocolName)
            }
            if let cipher = measurement.tlsCipherSuite {
                TechnicalRow(name: L10n.string("measure.details.tls_cipher"), value: cipher)
            }
            if let bytes = measurement.bodyBytes {
                TechnicalRow(name: L10n.string("measure.details.body_bytes"), value: String(bytes))
            }
        }
    }

    private var accessibilityDetails: String {
        var rows: [String] = []
        for stage in StageName.allCases {
            if let duration = measurement.duration(stage) {
                rows.append("\(stage.wireName) \(formatMilliseconds(duration))")
            }
        }
        if let address = measurement.resolvedAddress { rows.append(address) }
        if let version = measurement.httpVersion { rows.append("HTTP/\(version)") }
        if let protocolName = measurement.tlsProtocol { rows.append(protocolName) }
        if let cipher = measurement.tlsCipherSuite { rows.append(cipher) }
        if let bytes = measurement.bodyBytes { rows.append(String(bytes)) }
        return rows.joined(separator: ", ")
    }

    private var accessibilitySummary: String {
        let status = success ? L10n.httpStatus(measurement.responseCode ?? 0) : L10n.string("measure.failed")
        return "\(status), \(measurement.target), \(formatMilliseconds(measurement.totalNanos))"
    }

    private static func timestamp(_ epochMillis: Int64) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: Double(epochMillis) / 1_000.0))
    }
}
