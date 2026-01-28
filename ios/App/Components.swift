import SwiftUI
import ResonanceTheme

enum AppTheme {
    static var definition: ResonanceThemeDefinition { ResonanceBrand.selected }
    static var colors: ResonanceColors { definition.colors }
    static var spacing: ResonanceSpacing { definition.spacing }
    static var radii: ResonanceRadii { definition.radii }
}

struct ResonanceCard<Content: View>: View {
    @ViewBuilder var content: Content
    var padding: CGFloat = AppTheme.spacing.xLarge

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.radii.card, style: .continuous)
                    .fill(AppTheme.colors.surfaceVariantColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.radii.card, style: .continuous)
                    .strokeBorder(AppTheme.colors.outlineColor.opacity(0.55), lineWidth: 1)
            )
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(AppTheme.colors.onSurfaceColor)
            .padding(.horizontal, AppTheme.spacing.large)
            .padding(.vertical, AppTheme.spacing.medium)
            .background(
                Capsule(style: .continuous)
                    .fill(AppTheme.colors.surfaceColor)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(AppTheme.colors.outlineColor.opacity(0.7), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            .padding(.horizontal, AppTheme.spacing.xLarge)
            .accessibilityIdentifier("toast")
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct TechnicalRow: View {
    let name: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.spacing.medium) {
            Text(name)
                .font(.caption)
                .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
            Spacer(minLength: AppTheme.spacing.small)
            Text(verbatim: value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppTheme.colors.onSurfaceColor)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(name): \(value)"))
    }
}
