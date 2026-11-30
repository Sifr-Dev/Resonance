import SwiftUI
import ResonanceCore
import ResonanceData

@main
struct ResonanceApp: App {
    @StateObject private var model: AppModel

    init() {
        let environment = AppEnvironment.make()
        _model = StateObject(wrappedValue: AppModel(
            historyStore: environment.history,
            settingsStore: environment.settings,
            probe: environment.probe,
            exporter: environment.exporter
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

struct AppEnvironment {
    let history: HistoryStore
    let settings: SettingsStore
    let probe: NetworkProbe
    let exporter: MeasurementExporter

    static func make() -> AppEnvironment {
        let arguments = ProcessInfo.processInfo.arguments
        let uiTesting = arguments.contains("-uiTesting")
        let folder: URL
        if uiTesting {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("resonance-ui-tests", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
        } else {
            folder = (try? ResonanceStoreLocation.applicationSupport())
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("Resonance", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let userAgent = "Resonance/\(version) iOS/\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        return AppEnvironment(
            history: HistoryStore(fileURL: folder.appendingPathComponent("history.json")),
            settings: SettingsStore(fileURL: folder.appendingPathComponent("settings.json")),
            probe: NetworkProbe(config: ProbeConfig(userAgent: userAgent)),
            exporter: MeasurementExporter(appVersion: version)
        )
    }
}

struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $model.selectedTab) {
                NavigationStack {
                    MeasureView(model: model)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbarTitle }
                        .toolbarBackground(AppTheme.colors.backgroundColor, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                        .toolbarColorScheme(.dark, for: .navigationBar)
                }
                .tabItem { Label(L10n.measureTab, systemImage: "speedometer") }
                .tag(AppTab.measure)

                NavigationStack {
                    HistoryView(model: model)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbarTitle }
                        .toolbarBackground(AppTheme.colors.backgroundColor, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                        .toolbarColorScheme(.dark, for: .navigationBar)
                }
                .tabItem { Label(L10n.historyTab, systemImage: "clock.arrow.circlepath") }
                .tag(AppTab.history)
            }
            .tint(AppTheme.colors.primaryColor)
            .background(AppTheme.colors.backgroundColor.ignoresSafeArea())

            if let message = model.message {
                ToastView(text: message)
                    .padding(.bottom, 72)
                    .onTapGesture { model.messageShown() }
            }
        }
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.2), value: model.message)
        .task { await model.start() }
        .fileExporter(
            isPresented: Binding(
                get: { model.exportRequest != nil },
                set: { presented in
                    if !presented { model.exportRequest = nil }
                }
            ),
            document: model.exportRequest?.document,
            contentType: model.exportRequest?.contentType ?? .json,
            defaultFilename: model.exportRequest?.filename
        ) { result in
            model.finishExport(result)
        }
    }

    @ToolbarContentBuilder
    private var toolbarTitle: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(L10n.appTitle)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.colors.onBackgroundColor)
                Text(L10n.appSubtitle)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.colors.onSurfaceVariantColor)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("app_header")
        }
    }
}
