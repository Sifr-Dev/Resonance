import SwiftUI
import ResonanceCore

struct MeasureView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.spacing.large) {
                VStack(alignment: .leading, spacing: AppTheme.spacing.small) {
                    Text(L10n.measureTitle)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(AppTheme.colors.onBackgroundColor)
                    Text(L10n.measureDescription)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                }
                .accessibilityElement(children: .combine)

                urlField

                if model.running {
                    Button(action: model.cancel) {
                        Label(L10n.cancelMeasurement, systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppTheme.colors.primaryColor)
                    .controlSize(.large)
                    .accessibilityIdentifier("cancel_probe")
                } else {
                    Button(action: model.run) {
                        Label(L10n.runMeasurement, systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.colors.primaryColor)
                    .foregroundStyle(AppTheme.colors.onPrimaryColor)
                    .controlSize(.large)
                    .accessibilityIdentifier("run_probe")
                }

                result

                Text(L10n.footer)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                    .padding(.top, AppTheme.spacing.small)
                    .padding(.bottom, AppTheme.spacing.xxLarge)
            }
            .padding(.horizontal, AppTheme.spacing.xLarge)
            .padding(.top, AppTheme.spacing.small)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppTheme.colors.backgroundColor)
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: AppTheme.spacing.small) {
            Text(L10n.urlLabel)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
            TextField("", text: Binding(
                get: { model.targetInput },
                set: model.setTarget
            ), prompt: Text(L10n.urlPlaceholder))
            .font(.body.monospaced())
            .foregroundStyle(AppTheme.colors.onSurfaceColor)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .onSubmit(model.run)
            .disabled(model.running)
            .padding(AppTheme.spacing.medium)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.radii.control, style: .continuous)
                    .fill(AppTheme.colors.surfaceColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.radii.control, style: .continuous)
                    .strokeBorder(
                        model.validationError == nil ? AppTheme.colors.outlineColor : AppTheme.colors.errorColor,
                        lineWidth: model.validationError == nil ? 1 : 2
                    )
            )
            .accessibilityIdentifier("target_input")
            .accessibilityLabel(Text(L10n.urlLabel))
            .accessibilityHint(Text(L10n.string("measure.url_hint")))

            Text(model.validationError ?? L10n.string("measure.url_hint"))
                .font(.caption)
                .foregroundStyle(model.validationError == nil ? AppTheme.colors.onSurfaceVariantColor : AppTheme.colors.errorColor)
                .accessibilityIdentifier("url_supporting_text")
        }
    }

    @ViewBuilder
    private var result: some View {
        if model.running {
            ResonanceCard {
                HStack(spacing: AppTheme.spacing.large) {
                    ProgressView()
                        .tint(AppTheme.colors.primaryColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.runningTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(L10n.runningDetail)
                            .font(.caption)
                            .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                    }
                }
            }
            .accessibilityIdentifier("running_card")
            .accessibilityElement(children: .combine)
        } else if let latest = model.latest {
            MeasurementCardView(measurement: latest, compact: false)
                .id(latest.id)
        } else {
            ResonanceCard {
                VStack(alignment: .leading, spacing: AppTheme.spacing.small) {
                    Text(L10n.emptyTitle)
                        .font(.subheadline.weight(.semibold))
                    Text(L10n.emptyBody)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
                }
            }
            .accessibilityIdentifier("empty_result")
        }
    }
}
