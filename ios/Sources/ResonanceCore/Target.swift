import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A validated, single HTTP(S) endpoint. No credentials, fragments or
/// redirects are accepted.
public struct Target: Equatable, Sendable {
    public let scheme: String
    public let host: String
    public let port: Int
    public let pathAndQuery: String

    public init(scheme: String, host: String, port: Int, pathAndQuery: String) {
        self.scheme = scheme
        self.host = host
        self.port = port
        self.pathAndQuery = pathAndQuery
    }

    public var isTLS: Bool { scheme == "https" }

    public var authority: String {
        var value = ""
        if host.contains(":") {
            value += "[\(host)]"
        } else {
            value += host
        }
        if port != Target.defaultPort(for: scheme) {
            value += ":\(port)"
        }
        return value
    }

    public var normalized: String { "\(scheme)://\(authority)\(pathAndQuery)" }

    public static func defaultPort(for scheme: String) -> Int {
        scheme == "https" ? 443 : 80
    }
}

public struct TargetValidationError: Error, Equatable, LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }

    public init(_ message: String) {
        self.message = message
    }
}

/// Parses exactly one absolute HTTP(S) URL, mirroring the Android
/// `TargetParser` rules: 2,048 character ceiling, IDN host mapping, bracketed
/// IPv6, explicit port validation, and rejection of userinfo and fragments.
public enum TargetParser {
    public static let maxURLLength = 2_048

    public static func parse(_ input: String) throws -> Target {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { try fail("Enter an HTTP or HTTPS URL.") }
        if value.utf16.count > maxURLLength { try fail("URLs are limited to \(maxURLLength) characters.") }
        if value.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }) {
            try fail("The URL cannot contain spaces or control characters.")
        }

        guard let separator = value.range(of: "://") else {
            try fail("Enter a complete, valid URL, for example https://example.com/.")
        }
        let schemeText = String(value[value.startIndex..<separator.lowerBound])
        guard isSchemeToken(schemeText) else {
            try fail("Enter a complete, valid URL, for example https://example.com/.")
        }
        let scheme = schemeText.lowercased()
        guard scheme == "http" || scheme == "https" else {
            try fail("Only http:// and https:// URLs are supported.")
        }

        let remainder = String(value[separator.upperBound...])
        if remainder.isEmpty { try fail("Include a hostname after \(scheme)://.") }
        if remainder.contains("#") {
            try fail("Remove the URL fragment (#...); it is not sent to a server.")
        }

        let authorityEnd = remainder.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? remainder.endIndex
        let rawAuthority = String(remainder[remainder.startIndex..<authorityEnd])
        let tail = String(remainder[authorityEnd...])
        if rawAuthority.isEmpty { try fail("Include a hostname after \(scheme)://.") }
        if rawAuthority.contains("@") {
            try fail("URLs containing usernames, passwords, or credentials are not supported.")
        }

        let parsed = try parseAuthority(rawAuthority, scheme: scheme)
        let pathAndQuery: String
        if tail.isEmpty {
            pathAndQuery = "/"
        } else if tail.hasPrefix("?") {
            pathAndQuery = "/" + tail
        } else {
            pathAndQuery = tail
        }
        if !pathAndQuery.hasPrefix("/") { try fail("The URL path is invalid.") }

        return Target(scheme: scheme, host: parsed.host, port: parsed.port, pathAndQuery: pathAndQuery)
    }

    private static func fail(_ message: String) throws -> Never {
        throw TargetValidationError(message)
    }
}

struct ParsedAuthority {
    var host: String
    var port: Int
}

func isSchemeToken(_ value: String) -> Bool {
    guard let first = value.first, first.isASCII, first.isLetter else { return false }
    return value.allSatisfy { character in
        character.isASCII && (character.isLetter || character.isNumber || character == "+" || character == "-" || character == ".")
    }
}

/// Shared authority parser used by the request target and by redirect
/// classification. It returns a normalized lowercase host and a validated
/// explicit or default port.
func parseAuthority(_ rawAuthority: String, scheme: String) throws -> ParsedAuthority {
    func fail(_ message: String) throws -> Never { throw TargetValidationError(message) }

    var rawHost: String
    var portText: String?

    if rawAuthority.hasPrefix("[") {
        guard let close = rawAuthority.firstIndex(of: "]") else {
            try fail("The bracketed IP address or port is invalid.")
        }
        rawHost = String(rawAuthority[rawAuthority.index(after: rawAuthority.startIndex)..<close])
        let after = String(rawAuthority[rawAuthority.index(after: close)...])
        if after.isEmpty {
            portText = nil
        } else if after.hasPrefix(":") {
            portText = String(after.dropFirst())
        } else {
            try fail("The bracketed IP address or port is invalid.")
        }
        guard isValidIPv6(rawHost) else { try fail("The bracketed IPv6 address is invalid.") }
        rawHost = rawHost.lowercased()
    } else {
        if rawAuthority.contains(":") {
            guard let colon = rawAuthority.lastIndex(of: ":") else { try fail("The hostname or port is invalid.") }
            let candidateHost = String(rawAuthority[rawAuthority.startIndex..<colon])
            if candidateHost.contains(":") {
                try fail("IPv6 addresses must be enclosed in brackets.")
            }
            rawHost = candidateHost
            portText = String(rawAuthority[rawAuthority.index(after: colon)...])
        } else {
            rawHost = rawAuthority
            portText = nil
        }
        if rawHost.isEmpty { try fail("The hostname cannot be empty.") }
        rawHost = try normalizeHost(rawHost)
    }

    let port: Int
    if let portText, !portText.isEmpty {
        guard portText.allSatisfy(\.isNumber), let parsed = Int(portText) else {
            try fail("The URL port is invalid.")
        }
        guard (1...65_535).contains(parsed) else {
            try fail("The port must be between 1 and 65535.")
        }
        port = parsed
    } else {
        port = Target.defaultPort(for: scheme)
    }

    return ParsedAuthority(host: rawHost, port: port)
}

func normalizeHost(_ rawHost: String) throws -> String {
    func fail(_ message: String) throws -> Never { throw TargetValidationError(message) }

    let host = rawHost.lowercased()
    if host.isEmpty { try fail("The hostname cannot be empty.") }
    if host.contains(":") { try fail("IPv6 addresses must be enclosed in brackets.") }
    if host.hasSuffix(".") { try fail("The hostname is not a valid DNS name or IP address.") }

    // Java's IDN.toASCII applies STD3 rules. Reproduce the parts that matter
    // for a single DNS name: per-label length, hyphen placement, allowed
    // characters, and Punycode encoding of Unicode labels.
    var asciiLabels: [String] = []
    for label in host.split(separator: ".", omittingEmptySubsequences: false).map(String.init) {
        if label.isEmpty { try fail("The hostname is not a valid DNS name or IP address.") }
        let asciiLabel: String
        if label.unicodeScalars.allSatisfy({ $0.isASCII }) {
            asciiLabel = label
        } else {
            guard let encoded = punycodeEncode(label) else {
                try fail("The hostname is not a valid DNS name or IP address.")
            }
            asciiLabel = "xn--" + encoded
        }
        guard isValidASCIIDNSLabel(asciiLabel) else {
            try fail("The hostname is not a valid DNS name or IP address.")
        }
        asciiLabels.append(asciiLabel)
    }

    let ascii = asciiLabels.joined(separator: ".")
    if ascii.utf8.count > 253 { try fail("The hostname is not a valid DNS name or IP address.") }

    if ascii.allSatisfy({ $0.isNumber || $0 == "." }) {
        let parts = ascii.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count != 4 || parts.contains(where: { Int($0).map { !(0...255).contains($0) } ?? true }) {
            try fail("The IPv4 address is invalid.")
        }
    }
    return ascii
}

func isValidASCIIDNSLabel(_ label: String) -> Bool {
    guard (1...63).contains(label.utf8.count) else { return false }
    let characters = Array(label)
    guard let first = characters.first, first.isLowercaseLetterOrDigit,
          let last = characters.last, last.isLowercaseLetterOrDigit
    else { return false }
    return characters.allSatisfy { $0.isLowercaseLetterOrDigit || $0 == "-" }
}

private extension Character {
    var isLowercaseLetterOrDigit: Bool {
        ("a"..."z").contains(self) || ("0"..."9").contains(self)
    }
}

func isValidIPv6(_ host: String) -> Bool {
    guard !host.isEmpty else { return false }
    guard host.unicodeScalars.allSatisfy({ $0.isASCII && ($0.isASCIIHexDigit || $0 == ":" || $0 == ".") }) else {
        return false
    }
    #if canImport(Darwin) || canImport(Glibc)
    var address = in6_addr()
    return host.withCString { inet_pton(AF_INET6, $0, &address) } == 1
    #else
    return false
    #endif
}

private extension Unicode.Scalar {
    var isASCIIHexDigit: Bool {
        guard isASCII else { return false }
        switch value {
        case 48...57, 65...70, 97...102: return true
        default: return false
        }
    }
}

// MARK: - Punycode (RFC 3492)

private let punycodeBase = 36
private let punycodeTMin = 1
private let punycodeTMax = 26
private let punycodeSkew = 38
private let punycodeDamp = 700
private let punycodeInitialBias = 72
private let punycodeInitialN = 128

func punycodeEncode(_ input: String) -> String? {
    let codePoints = input.unicodeScalars.map { Int($0.value) }
    guard !codePoints.isEmpty else { return nil }

    var output: [Character] = codePoints.compactMap { value in
        guard value < 0x80, let scalar = UnicodeScalar(value) else { return nil }
        return Character(scalar)
    }
    let basicCount = output.count
    var handled = basicCount
    if basicCount > 0 { output.append("-") }

    var n = punycodeInitialN
    var delta = 0
    var bias = punycodeInitialBias

    while handled < codePoints.count {
        guard let next = codePoints.filter({ $0 >= n }).min() else { return nil }
        let increment = (next - n) * (handled + 1)
        if increment / (handled + 1) != (next - n) { return nil }
        delta += increment
        if delta < 0 { return nil }
        n = next

        for value in codePoints {
            if value < n {
                delta += 1
                if delta < 0 { return nil }
            } else if value == n {
                var q = delta
                var k = punycodeBase
                while true {
                    let threshold = k <= bias ? punycodeTMin : (k >= bias + punycodeTMax ? punycodeTMax : k - bias)
                    if q < threshold { break }
                    output.append(punycodeDigit(threshold + (q - threshold) % (punycodeBase - threshold)))
                    q = (q - threshold) / (punycodeBase - threshold)
                    k += punycodeBase
                }
                output.append(punycodeDigit(q))
                bias = punycodeAdapt(delta, handled + 1, handled == basicCount)
                delta = 0
                handled += 1
            }
        }
        delta += 1
        n += 1
    }
    return String(output)
}

private func punycodeAdapt(_ delta: Int, _ numPoints: Int, _ firstTime: Bool) -> Int {
    var delta = firstTime ? delta / punycodeDamp : delta / 2
    delta += delta / numPoints
    var k = 0
    while delta > ((punycodeBase - punycodeTMin) * punycodeTMax) / 2 {
        delta /= punycodeBase - punycodeTMin
        k += punycodeBase
    }
    return k + (punycodeBase - punycodeTMin + 1) * delta / (delta + punycodeSkew)
}

private func punycodeDigit(_ value: Int) -> Character {
    precondition((0..<36).contains(value))
    if value < 26 {
        return Character(UnicodeScalar(UInt8(97 + value)))
    }
    return Character(UnicodeScalar(UInt8(22 + value)))
}
