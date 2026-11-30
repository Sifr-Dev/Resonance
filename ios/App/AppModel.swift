import Foundation
import SwiftUI
import UniformTypeIdentifiers
import ResonanceCore
import ResonanceData

enum AppTab: Int, Hashable {
    case measure
    case history
}

@MainActor
final class AppModel: ObservableObject {
    @Published var targetInput = ""
    @Published var running = false
    @Published var latest: ProbeMeasurement?
    @Published var history: [ProbeMeasurement] = []
    @Published var selectedTab: AppTab = .measure
    @Published var validationError: String?
    @Published var message: String?
    @Published var exportRequest: ExportRequest?

    private let historyStore: HistoryStore
    private let settingsStore: SettingsStore
    private let probe: any NetworkMeasuring
    private let exporter: MeasurementExporter
    private var probeTask: Task<Void, Never>?
    private var messageTask: Task<Void, Never>?
    private var pendingExport: ExportRequest?
    private var started = false

    init(
        historyStore: HistoryStore,
        settingsStore: SettingsStore,
        probe: any NetworkMeasuring,
        exporter: MeasurementExporter
    ) {
        self.historyStore = historyStore
        self.settingsStore = settingsStore
        self.probe = probe
        self.exporter = exporter
    }

    func start() async {
        guard !started else { return }
        started = true
        let savedTarget = await settingsStore.lastTarget()
        if targetInput.isEmpty { targetInput = savedTarget }
        history = await historyStore.all()
    }

    func setTarget(_ value: String) {
        guard value.utf16.count <= TargetParser.maxURLLength else { return }
        targetInput = value
        validationError = nil
        if message != nil { message = nil }
    }

    func run() {
        guard probeTask == nil, !running else { return }
        let target: Target
        do {
            target = try TargetParser.parse(targetInput)
        } catch let error as TargetValidationError {
            validationError = error.message
            latest = nil
            return
        } catch {
            validationError = L10n.string("measure.invalid_url")
            latest = nil
            return
        }

        running = true
        validationError = nil
        latest = nil
        selectedTab = .measure
        message = nil

        probeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.running = false
                self.probeTask = nil
            }
            do {
                let result = try await probe.measure(target)
                if Task.isCancelled {
                    throw CancellationError()
                }
                let recorded: ProbeMeasurement
                do {
                    recorded = try await historyStore.append(result.measurement)
                    try? await settingsStore.saveLastTarget(target.normalized)
                } catch {
                    self.showMessage(L10n.string("toast.save_failed"))
                    return
                }
                self.latest = recorded
                self.history = await historyStore.all()
            } catch is CancellationError {
                // Cancellation is deliberately not a measurement.
            } catch {
                self.showMessage(L10n.toastUnexpected)
            }
        }
    }

    func cancel() {
        guard let task = probeTask else { return }
        task.cancel()
        probeTask = nil
        running = false
        showMessage(L10n.toastCancelled)
    }

    func clearHistory() {
        guard !running else { return }
        Task {
            do {
                try await historyStore.clear()
                latest = nil
                history = []
                showMessage(L10n.toastCleared)
            } catch {
                showMessage(L10n.string("toast.clear_failed"))
            }
        }
    }

    func prepareExport(_ format: ExportFormat) {
        guard !running else { return }
        Task {
            let snapshot = await historyStore.snapshot()
            guard !snapshot.isEmpty else { return }
            let data = exporter.export(snapshot, format: format)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let contentType: UTType = format == .csv
                ? .commaSeparatedText
                : (UTType(filenameExtension: "jsonl") ?? .json)
            let request = ExportRequest(
                document: ExportDocument(data: data),
                contentType: contentType,
                filename: "resonance-\(stamp).\(format.fileExtension)",
                count: snapshot.count,
                format: format
            )
            pendingExport = request
            exportRequest = request
        }
    }

    func finishExport(_ result: Result<URL, Error>) {
        guard let request = exportRequest ?? pendingExport else { return }
        exportRequest = nil
        pendingExport = nil
        switch result {
        case .success:
            showMessage(L10n.exported(request.count, L10n.formatName(request.format)))
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError { return }
            showMessage(L10n.toastExportFailed)
        }
    }

    func messageShown() {
        message = nil
    }

    func showMessage(_ value: String) {
        messageTask?.cancel()
        message = value
        messageTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }

    var historyCount: Int { history.count }

    /// Test seam: awaits the current probe task without changing product
    /// behaviour. The UI never needs to call it.
    func waitUntilFinished() async {
        if let task = probeTask {
            await task.value
        }
    }
}
