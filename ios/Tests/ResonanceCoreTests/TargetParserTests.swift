import XCTest
@testable import ResonanceCore

final class TargetParserTests: XCTestCase {
    func testNormalizesHTTPSDefaultsAndPreservesQuery() throws {
        XCTAssertEqual(
            try TargetParser.parse(" HTTPS://example.com/path?q=one%20two ").normalized,
            "https://example.com/path?q=one%20two"
        )
    }

    func testAcceptsExplicitNonDefaultPortAndIDN() throws {
        XCTAssertEqual(
            try TargetParser.parse("http://bücher.example:8080").normalized,
            "http://xn--bcher-kva.example:8080/"
        )
    }

    func testAcceptsBracketedIPv6AndAuthority() throws {
        let target = try TargetParser.parse("https://[::1]:8443/a")
        XCTAssertEqual(target.host, "::1")
        XCTAssertEqual(target.authority, "[::1]:8443")
        XCTAssertEqual(target.normalized, "https://[::1]:8443/a")
    }

    func testAcceptsIPv4WithoutResolverParsing() throws {
        XCTAssertEqual(try TargetParser.parse("http://127.0.0.1").host, "127.0.0.1")
    }

    func testQueryOnlyTargetGetsSlashPath() throws {
        XCTAssertEqual(try TargetParser.parse("http://example.com?q=1").normalized, "http://example.com/?q=1")
    }

    func testRejectsCredentialsFragmentsWhitespaceAndOtherSchemes() {
        let inputs = [
            "ftp://example.com", "example.com", "https://user:password@example.com/",
            "https://user@example.com/", "https://example.com/#fragment", "https://exa mple.com/",
            "https://example.com/a b", "", "http:///path", "http://:80/",
        ]
        for input in inputs {
            XCTAssertThrowsError(try TargetParser.parse(input), "input <\(input)>")
        }
    }

    func testRejectsInvalidHostsPortsAndIPv4() {
        let inputs = [
            "http://example.com:0", "http://example.com:65536", "http://example.com:abc/",
            "http://-bad.example/", "http://bad-.example/", "http://bad_name.example/",
            "http://999.1.1.1/", "http://[::1/", "http://::1/", "http://[example.com]/",
        ]
        for input in inputs {
            XCTAssertThrowsError(try TargetParser.parse(input), "input <\(input)>")
        }
    }

    func testBoundariesPreventOversizedURLs() {
        let input = "http://example.com/" + String(repeating: "a", count: 2_100)
        XCTAssertThrowsError(try TargetParser.parse(input))
    }

    func testExactValidationMessages() {
        XCTAssertThrowsError(try TargetParser.parse("")) { error in
            XCTAssertEqual((error as? TargetValidationError)?.message, "Enter an HTTP or HTTPS URL.")
        }
        XCTAssertThrowsError(try TargetParser.parse("ftp://example.com")) { error in
            XCTAssertEqual((error as? TargetValidationError)?.message, "Only http:// and https:// URLs are supported.")
        }
    }
}
