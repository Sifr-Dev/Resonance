import Foundation

/// Classifies the redirect boundary a measurement stopped at. Redirects are
/// never followed; this answers "where did the server point, and is that
/// boundary safe?".
///
/// Only `scheme://authority` is retained. Path, query, fragment and userinfo
/// are dropped: redirect URLs routinely carry single-use tokens and session
/// identifiers, and Resonance never persists request or response payloads.
public enum RedirectClassifier {
    /// Status codes that carry a redirect location (RFC 9110 section 15.4,
    /// plus the legacy 300 and 305 codes the Android client accepts).
    public static let redirectCodes: Set<Int> = [300, 301, 302, 303, 305, 307, 308]

    public static func isRedirect(_ code: Int) -> Bool {
        redirectCodes.contains(code)
    }

    public static func classify(origin: Target, location: String?) -> Redirect {
        guard let location, !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Redirect(target: nil, kind: .unresolved)
        }
        if location.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
        }) {
            return Redirect(target: nil, kind: .unresolved)
        }

        let absolute: String
        if location.hasPrefix("//") {
            absolute = "\(origin.scheme):\(location)"
        } else if let schemeEnd = location.firstIndex(of: ":") {
            let scheme = String(location[location.startIndex..<schemeEnd]).lowercased()
            guard isSchemeToken(String(location[location.startIndex..<schemeEnd])) else {
                return Redirect(target: nil, kind: .unresolved)
            }
            guard scheme == "http" || scheme == "https" else {
                return Redirect(target: nil, kind: .unresolved)
            }
            absolute = location
        } else {
            // A path-, query- or fragment-only reference inherits the origin.
            return Redirect(target: originOrigin(origin, scheme: origin.scheme), kind: .sameOrigin)
        }

        guard let separator = absolute.range(of: "://") else {
            return Redirect(target: nil, kind: .unresolved)
        }
        let scheme = String(absolute[absolute.startIndex..<separator.lowerBound]).lowercased()
        guard scheme == "http" || scheme == "https" else {
            return Redirect(target: nil, kind: .unresolved)
        }
        let remainder = String(absolute[separator.upperBound...])
        let authorityEnd = remainder.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? remainder.endIndex
        let authority = String(remainder[remainder.startIndex..<authorityEnd])
        guard !authority.isEmpty, !authority.contains("@") else {
            return Redirect(target: nil, kind: .unresolved)
        }
        guard let parsed = try? parseAuthority(authority, scheme: scheme) else {
            return Redirect(target: nil, kind: .unresolved)
        }

        let kind: RedirectKind
        if scheme == "http" && origin.scheme == "https" {
            kind = .downgrade
        } else if scheme == "https" && origin.scheme == "http" {
            kind = .upgrade
        } else if scheme == origin.scheme && parsed.host == origin.host && parsed.port == origin.port {
            kind = .sameOrigin
        } else {
            kind = .crossOrigin
        }
        return Redirect(target: originOrigin(origin, scheme: scheme, host: parsed.host, port: parsed.port), kind: kind)
    }

    private static func originOrigin(_ origin: Target, scheme: String, host: String? = nil, port: Int? = nil) -> String {
        let resolvedHost = host ?? origin.host
        let resolvedPort = port ?? (scheme == origin.scheme ? origin.port : Target.defaultPort(for: scheme))
        let target = Target(scheme: scheme, host: resolvedHost, port: resolvedPort, pathAndQuery: "/")
        return "\(scheme)://\(target.authority)"
    }
}
