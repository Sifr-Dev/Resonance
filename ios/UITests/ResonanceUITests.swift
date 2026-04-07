import XCTest
import Network

final class ResonanceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testInitialStateHasNoSampleMeasurements() {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["No measurement yet"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Completed attempts appear here and in local history. There are no sample readings."].exists)
        XCTAssertTrue(app.buttons["run_probe"].exists)
        attachScreenshot(app, name: "measure-initial")
    }

    func testInvalidURLShowsValidationInsteadOfHistory() {
        let app = launchApp()
        let field = app.textFields["target_input"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("ftp://example.com\n")
        XCTAssertTrue(app.staticTexts["Only http:// and https:// URLs are supported."].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "measure-validation")
    }

    func testHistoryStartsEmpty() {
        let app = launchApp()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No local measurements yet. Run a probe from the Measure tab."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["export_jsonl"].exists)
        XCTAssertTrue(app.buttons["clear_history"].exists)
        attachScreenshot(app, name: "history-empty")
    }

    func testRealLoopbackMeasurementCompletesAndEntersHistory() throws {
        let server = try LoopbackHTTPServer(
            response: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nContent-Type: text/plain\r\n\r\nok"
        )
        defer { server.stop() }
        let app = launchApp()
        addUIInterruptionMonitor(withDescription: "Local network") { alert in
            if alert.buttons["Allow"].exists {
                alert.buttons["Allow"].tap()
                return true
            }
            return false
        }

        let field = app.textFields["target_input"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("http://127.0.0.1:\(server.port)/\n")
        app.tap()

        let success = app.staticTexts["HTTP 200"]
        let failure = app.staticTexts["Measurement failed"]
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, !success.exists, !failure.exists {
            if app.alerts.firstMatch.exists {
                let allow = app.alerts.firstMatch.buttons["Allow"]
                if allow.exists { allow.tap() }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if failure.exists {
            attachScreenshot(app, name: "measure-failure")
            XCTFail("Live loopback measurement failed. UI: \(app.debugDescription)")
        }
        XCTAssertTrue(success.exists)
        XCTAssertTrue(app.staticTexts["response bytes discarded"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "measure-success")

        app.tabBars.buttons["History"].tap()
        let count = app.staticTexts["history_count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("1 stored"))
        XCTAssertTrue(app.buttons.matching(identifier: "history_measurement_1").firstMatch.exists)
        attachScreenshot(app, name: "history-one")
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        return app
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private final class LoopbackHTTPServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "resonance-ui-test-server")
    let port: UInt16

    init(response: String) throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed:
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: DispatchQueue(label: "resonance-ui-test-connection"))
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, let resolvedPort = listener.port else {
            listener.cancel()
            throw NSError(domain: "ResonanceUITests", code: 1)
        }
        port = resolvedPort.rawValue
    }

    func stop() {
        listener.cancel()
    }
}
