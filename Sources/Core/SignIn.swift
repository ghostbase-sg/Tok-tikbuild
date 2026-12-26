import Foundation

// Only categorical comparisons leave the process. A declaration is evidence of
// the signer's intent, not proof of an effective grant or a provider response.
struct SigningAssessment {
    enum Identity: Equatable {
        case unknown, exact, different, wildcard, malformed
    }
    struct Access {
        let bundleSuffix: Bool?
        let matchesSignedApp: Bool?
        let matchesDeclaredDefault: Bool?
        let prefixMismatch: Bool?
    }

    let identity: Identity
    let profileMatchesPrefix: Bool?
    let profileAllowsBundle: Bool?
    let profileAllowsDeclaration: Bool?
    let prefixMatches: Bool?
    let groupDeclared: Bool?
    let defaultIsApp: Bool?
    let defaultIsWildcard: Bool?
    private let bundle: String?
    private let declaredID: String?
    private let declaredDefault: String?
    private let metadataPrefix: String?

    private static func prefix(_ value: String?) -> String? {
        guard var value else { return nil }
        if value.hasSuffix(".") { value.removeLast() }
        guard value.count == 10, value.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) })
        else { return nil }
        return value
    }
    private static func split(_ value: String?) -> (String,String)? {
        guard let value, let dot = value.firstIndex(of:"."),
              let prefix = prefix(String(value[..<dot])) else { return nil }
        let suffix = String(value[value.index(after:dot)...])
        guard !suffix.isEmpty, !suffix.hasPrefix("."), !suffix.hasSuffix("."), !suffix.contains("..")
        else { return nil }
        return (prefix,suffix)
    }
    init(info: [String:Any], claims: [String:Any]?, profileAppID: String? = nil) {
        let id = info["CFBundleIdentifier"] as? String
        let actual = claims?["application-identifier"] as? String
        let legacy = Self.prefix(info["AppIdentifierPrefix"] as? String)
        bundle = id
        metadataPrefix = legacy
        if let (prefix,suffix) = Self.split(actual), let id, !id.isEmpty {
            prefixMatches = legacy.map { prefix == $0 }
            if suffix.contains("*") { identity = .wildcard; declaredID = nil }
            else {
                identity = suffix == id ? .exact:.different
                declaredID = actual
            }
        } else {
            prefixMatches = nil
            identity = claims?["application-identifier"] != nil ? .malformed:.unknown
            declaredID = nil
        }
        // A wildcard in a profile is an allow-list pattern. The signed
        // application-identifier of an app is a separate, concrete claim.
        if let (expected,pattern) = Self.split(profileAppID),
           !pattern.dropLast().contains("*"), let id, !id.isEmpty {
            func covers(_ name: String) -> Bool {
                pattern.hasSuffix("*") ? name.hasPrefix(String(pattern.dropLast())):pattern == name
            }
            profileAllowsBundle = covers(id)
            if let (prefix,name) = Self.split(declaredID) {
                profileMatchesPrefix = prefix == expected
                profileAllowsDeclaration = prefix == expected && covers(name)
            } else {
                profileMatchesPrefix = nil
                profileAllowsDeclaration = nil
            }
        } else {
            profileMatchesPrefix = nil
            profileAllowsBundle = nil
            profileAllowsDeclaration = nil
        }
        let rawGroups = claims?["keychain-access-groups"]
        let groups = rawGroups as? [String]
        if rawGroups != nil && groups == nil {
            declaredDefault = nil
            defaultIsWildcard = nil
        } else if let first = groups?.first {
            defaultIsWildcard = first.contains("*")
            declaredDefault = first.isEmpty || first.contains("*") ? nil:first
        } else {
            // Apple uses the application identifier when no access group was supplied.
            declaredDefault = declaredID
            defaultIsWildcard = declaredID == nil ? nil:false
        }
        if let declaredID, let declaredDefault {
            defaultIsApp = declaredID == declaredDefault
        } else { defaultIsApp = nil }
        if let requested = info["APP_GROUP_NAME"] as? String, !requested.isEmpty, let claims {
            let raw = claims["com.apple.security.application-groups"]
            groupDeclared = raw == nil ? false:(raw as? [String])?.contains(requested)
        } else { groupDeclared = nil }
    }
    var exact: Bool? {
        switch identity { case .exact: return true; case .different: return false; default: return nil }
    }
    func compare(_ group: String?) -> Access {
        guard let group, !group.isEmpty, !group.contains("*") else {
            return Access(bundleSuffix:nil,matchesSignedApp:nil,matchesDeclaredDefault:nil,prefixMismatch:nil)
        }
        var suffix: Bool?
        var mismatch: Bool?
        if let (p,name) = Self.split(group), let bundle {
            suffix = name == bundle
            // A shared group is not an alternative source for the app's prefix.
            if name == bundle, let metadataPrefix { mismatch = metadataPrefix != p }
        }
        return Access(bundleSuffix:suffix,matchesSignedApp:declaredID.map { $0 == group },
                      matchesDeclaredDefault:declaredDefault.map { $0 == group },prefixMismatch:mismatch)
    }
}

// One uninterrupted, visible loading indicator. Time spent in another scene,
// the background or an unobserved gap must never become a sign-in timeout.
struct SignInWait {
    enum Notice: Equatable { case offline, prolonged }
    static let threshold: TimeInterval = 20
    private(set) var began: TimeInterval?
    private var last: TimeInterval?
    private var offlineSince: TimeInterval?
    private var shown = false

    mutating func reset() { self = Self() }
    mutating func observe(now: TimeInterval, sameIndicator: Bool,
                          loading: Bool, offline: Bool) -> Notice? {
        guard loading else { reset(); return nil }
        if !sameIndicator || last.map({ now < $0 || now - $0 > 5 }) == true { reset() }
        last = now
        if began == nil { began = now }
        if !offline { offlineSince = nil }
        else if offlineSince == nil { offlineSince = now }
        guard !shown, let began else { return nil }
        if let since = offlineSince, now - since >= 4 { shown = true; return .offline }
        if now - began >= Self.threshold { shown = true; return .prolonged }
        return nil
    }
}
