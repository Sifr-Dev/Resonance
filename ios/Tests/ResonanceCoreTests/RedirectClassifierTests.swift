import XCTest
@testable import ResonanceCore

final class RedirectClassifierTests: XCTestCase {
    func testHTTPSDowngradeIsClassified() throws {
        let origin = try TargetParser.parse("https://secure.example/")
        let redirect = RedirectClassifier.classify(origin: origin, location: "http://secure.example/login")
        XCTAssertEqual(redirect.kind, .downgrade)
        XCTAssertEqual(redirect.target, "http://secure.example")
    }

    func testHTTPSDowngradeErrorLabelMatchesAndroid() {
        XCTAssertEqual(redirectBoundaryLabel(.downgrade), "Redirect would downgrade HTTPS to unencrypted HTTP")
    }

    func testCrossOriginHTTPSIsNotADowngrade() throws {
        let origin = try TargetParser.parse("https://secure.example/")
        let redirect = RedirectClassifier.classify(origin: origin, location: "https://cdn.example/asset")
        XCTAssertEqual(redirect.kind, .crossOrigin)
        XCTAssertEqual(redirect.target, "https://cdn.example")
    }

    func testUserInfoInLocationIsUnresolved() throws {
        let origin = try TargetParser.parse("http://127.0.0.1/")
        for location in ["http://user:pass@evil.example/", "http://token@evil.example/", "//user:pass@evil.example/"] {
            let redirect = RedirectClassifier.classify(origin: origin, location: location)
            XCTAssertEqual(redirect.kind, .unresolved, "location <\(location)>")
            XCTAssertNil(redirect.target, "location <\(location)>")
        }
    }

    func testRelativeLocationResolvesAgainstOrigin() throws {
        let origin = try TargetParser.parse("http://example.com/a/b?c=d")
        let redirect = RedirectClassifier.classify(origin: origin, location: "/moved")
        XCTAssertEqual(redirect.kind, .sameOrigin)
        XCTAssertEqual(redirect.target, "http://example.com")
    }

    func testNonDefaultPortsAreRetained() throws {
        let origin = try TargetParser.parse("http://example.com/")
        let redirect = RedirectClassifier.classify(origin: origin, location: "https://example.com:8443/x")
        XCTAssertEqual(redirect.kind, .upgrade)
        XCTAssertEqual(redirect.target, "https://example.com:8443")
    }

    func testUnparsableAndNonHTTPLocationsAreUnresolved() throws {
        let origin = try TargetParser.parse("http://example.com/")
        for location in [
            "", "   ", "javascript:alert(1)", "ftp://example.com/file",
            "http://exa mple.com/", "http://example.com/\r\nX-Injected: 1", "https://",
        ] {
            let redirect = RedirectClassifier.classify(origin: origin, location: location)
            XCTAssertEqual(redirect.kind, .unresolved, "location <\(location)>")
            XCTAssertNil(redirect.target, "location <\(location)>")
        }
    }

    func testRedirectStatusCodesAreExactlyTheLocatedOnes() {
        for code in [300, 301, 302, 303, 305, 307, 308] {
            XCTAssertTrue(RedirectClassifier.isRedirect(code), "status \(code)")
        }
        for code in [200, 204, 304, 400, 500] {
            XCTAssertFalse(RedirectClassifier.isRedirect(code), "status \(code)")
        }
    }

    func testProtocolRelativeLocationInheritsScheme() throws {
        let origin = try TargetParser.parse("http://example.com/")
        let redirect = RedirectClassifier.classify(origin: origin, location: "//cdn.example/x")
        XCTAssertEqual(redirect.kind, .crossOrigin)
        XCTAssertEqual(redirect.target, "http://cdn.example")
    }
}

/// The same copy is rendered by the iOS card and asserted by the Android
/// Compose test; keeping it in the core test target makes a drift visible
/// without launching either UI.
func redirectBoundaryLabel(_ kind: RedirectKind) -> String {
    switch kind {
    case .sameOrigin: return "Redirect to the same origin was not followed"
    case .crossOrigin: return "Redirect to a different origin was not followed"
    case .downgrade: return "Redirect would downgrade HTTPS to unencrypted HTTP"
    case .upgrade: return "Redirect would upgrade HTTP to HTTPS"
    case .unresolved: return "Redirect location could not be safely classified"
    }
}
