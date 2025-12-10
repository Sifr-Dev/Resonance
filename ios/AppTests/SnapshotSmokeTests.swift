import XCTest
import SwiftUI
import ResonanceCore
@testable import Resonance

@MainActor
final class SnapshotSmokeTests: XCTestCase {
    func testMeasurementCardRendersToAnImage() throws {
        let measurement = ProbeMeasurement(
            id: 1, target: "https://example.com/", startedAtEpochMillis: 0,
            outcome: .success, totalNanos: 50_000_000,
            stages: [
                StageTiming(stage: .dns, durationNanos: 1_000_000),
                StageTiming(stage: .tcp, durationNanos: 2_000_000),
                StageTiming(stage: .tls, durationNanos: 3_000_000),
                StageTiming(stage: .httpHeaders, durationNanos: 4_000_000),
                StageTiming(stage: .httpBody, durationNanos: 5_000_000),
            ],
            resolvedAddress: "192.0.2.1", responseCode: 200, httpVersion: "1.1",
            tlsProtocol: "TLSv1.3", tlsCipherSuite: "TLS_AES_128_GCM_SHA256", bodyBytes: 123
        )
        let view = MeasurementCardView(measurement: measurement, compact: false)
            .frame(width: 390)
            .padding()
            .background(AppTheme.colors.backgroundColor)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
        let attachment = XCTAttachment(image: image)
        attachment.name = "measurement-card"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testFailureCardRendersWithoutSampleData() throws {
        let measurement = ProbeMeasurement(
            id: 2, target: "https://example.com/", startedAtEpochMillis: 0,
            outcome: .failure, totalNanos: 50_000_000, stages: [],
            failureStage: .dns, failureCode: .dnsFailure,
            failureMessage: FailureKind.dnsFailure.userMessage
        )
        let renderer = ImageRenderer(
            content: MeasurementCardView(measurement: measurement, compact: true)
                .frame(width: 390)
                .padding()
                .background(AppTheme.colors.backgroundColor)
        )
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage)
        let attachment = XCTAttachment(image: image)
        attachment.name = "failure-card"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
