import SwiftUI
import ResonanceCore

struct HistoryView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.spacing.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.historyTitle)
                        .font(.title2)
                        .foregroundStyle(AppTheme.colors.onBackgroundColor)
                    Text(L10n.historyCount(model.historyCount))
                        .font(.footnote)
                        .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                        .accessibilityIdentifier("history_count")
                }
                .padding(.bottom, AppTheme.spacing.small)

                HStack(spacing: AppTheme.spacing.small) {
                    Button(L10n.exportJSONL) { model.prepareExport(.jsonl) }
                        .buttonStyle(.bordered)
                        .disabled(model.running || model.history.isEmpty)
                        .accessibilityIdentifier("export_jsonl")
                    Button(L10n.exportCSV) { model.prepareExport(.csv) }
                        .buttonStyle(.bordered)
                        .disabled(model.running || model.history.isEmpty)
                        .accessibilityIdentifier("export_csv")
                    Spacer(minLength: 0)
                    Button {
                        confirmingClear = true
                    } label: {
                        Image(systemName: "trash")
                            .accessibilityLabel(Text(L10n.clearHistory))
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.running || model.history.isEmpty)
                    .accessibilityIdentifier("clear_history")
                }
                .tint(AppTheme.colors.primaryColor)

                if model.history.isEmpty {
                    ResonanceCard {
                        Text(L10n.historyEmpty)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                    }
                    .accessibilityIdentifier("history_empty")
                } else {
                    ForEach(model.history) { measurement in
                        MeasurementCardView(measurement: measurement, compact: true)
                    }
                }

                Spacer(minLength: AppTheme.spacing.xxLarge)
            }
            .padding(.horizontal, AppTheme.spacing.xLarge)
            .padding(.top, AppTheme.spacing.small)
        }
        .background(AppTheme.colors.backgroundColor)
        .alert(L10n.clearTitle, isPresented: $confirmingClear) {
            Button(L10n.clearConfirm, role: .destructive) {
                model.clearHistory()
            }
            Button(L10n.clearKeep, role: .cancel) {}
        } message: {
            Text(L10n.clearBody)
        }
    }
}
