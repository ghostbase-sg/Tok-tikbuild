import Foundation

// Advisory only. Inspect the XML entitlement declaration of this running executable.
// Compare an optional profile hint, never a trust decision or a verification of CMS.
// A different layout (including DER-only entitlements) is reported as unknown.
struct InstallationAudit {
    let count: Int
    let queries: Int
    let google: Bool?
    let facebook: Bool?
    let googleBundle: Bool?
    let intendedID: Bool?
    let apple: Bool?
    let signing: SigningAssessment
    var signingID: Bool? { signing.exact }
    var prefix: Bool? { signing.prefixMatches }
    var sharedContainer: Bool? { signing.groupDeclared }
    var primaryGroup: Bool? { signing.defaultIsApp }

    static func read() -> Self {
        let bundle = Bundle.main
        let info = bundle.infoDictionary ?? [:]
        let client = bundle.url(forResource:"GoogleService-Info",withExtension:"plist").flatMap(readPlist)
        let pattern = bundle.url(forResource:"embedded",withExtension:"mobileprovision").flatMap(profilePattern)
        return Self(info:info,client:client,claims:bundle.executableURL.flatMap(declarations),profileAppID:pattern)
    }
    init(info: [String:Any], client: [String:Any]?, claims: [String:Any]?, profileAppID: String? = nil) {
        let types = info["CFBundleURLTypes"] as? [[String:Any]] ?? []
        let schemes = Set(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.map { $0.lowercased() })
        count = schemes.count
        queries = (info["LSApplicationQueriesSchemes"] as? [String])?.count ?? 0
        let id = info["CFBundleIdentifier"] as? String
        intendedID = (info["JerkTokInstallID"] as? String).map { $0 == id }
        googleBundle = (client?["BUNDLE_ID"] as? String).map { $0 == id }
        let keys = ["LOGIN_REVERSED_CLIENT_ID","REVERSED_CLIENT_ID"]
        var googleURLs = keys.compactMap { client?[$0] as? String }
        if let configured = info["GIDClientID"] as? String ?? client?["CLIENT_ID"] as? String {
            googleURLs.append(configured.split(separator:".").reversed().joined(separator:"."))
        }
        google = googleURLs.isEmpty ? nil : googleURLs.allSatisfy { !$0.isEmpty && schemes.contains($0.lowercased()) }
        let suffix = info["FacebookUrlSchemeSuffix"] as? String ?? ""
        facebook = (info["FacebookAppID"] as? String).map {
            !$0.isEmpty && schemes.contains(("fb"+$0+suffix).lowercased())
        }
        apple = claims.map { ($0["com.apple.developer.applesignin"] as? [String])?.contains("Default") == true }
        signing = SigningAssessment(info:info,claims:claims,profileAppID:profileAppID)
    }
    private static func plist(_ bytes: Data) -> [String:Any]? {
        (try? PropertyListSerialization.propertyList(from:bytes,options:[],format:nil)) as? [String:Any]
    }
    private static func readPlist(_ url: URL) -> [String:Any]? {
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              size < 262144, let data = try? Data(contentsOf:url) else { return nil }
        return plist(data)
    }

    // A readable XML subset is optional. DER-only, ambiguous or unavailable
    // formats yield no comparison. Nothing from this file is saved or exported.
    private static func profilePattern(_ url: URL) -> String? {
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              (1...2097152).contains(size), let bytes = try? Data(contentsOf:url),
              let open = bytes.range(of:Data("<plist".utf8)),
              let end = bytes.range(of:Data("</plist>".utf8),in:open.upperBound..<bytes.endIndex),
              bytes.range(of:Data("<plist".utf8),in:open.upperBound..<bytes.endIndex) == nil,
              let root = plist(bytes.subdata(in:open.lowerBound..<end.upperBound)),
              let entitlements = root["Entitlements"] as? [String:Any] else { return nil }
        return entitlements["application-identifier"] as? String
    }
    private static func declarations(_ url: URL) -> [String:Any]? {
        guard let f = try? FileHandle(forReadingFrom:url) else { return nil }
        defer { try? f.close() }
        func read(_ offset: Int, _ count: Int) -> Data? {
            guard offset >= 0, (1...1048576).contains(count) else { return nil }
            do {
                try f.seek(toOffset:UInt64(offset))
                guard let d = try f.read(upToCount:count), d.count == count else { return nil }
                return d
            } catch { return nil }
        }
        func word(_ d: Data,_ i: Int, big: Bool = false) -> Int {
            let b = d[i..<(i+4)]
            return big ? b.reduce(0) { ($0 << 8) | Int($1) } : b.reversed().reduce(0) { ($0 << 8) | Int($1) }
        }
        guard let h = read(0,32), word(h,0) == 0xfeedfacf,
              let table = read(32,word(h,20)) else { return nil }
        var position = 0
        for _ in 0..<min(word(h,16),4096) {
            guard position+8 <= table.count else { return nil }
            let size = word(table,position+4)
            guard size >= 8, position+size <= table.count else { return nil }
            defer { position += size }
            guard word(table,position) == 0x1d, size >= 16 else { continue }
            let offset = word(table,position+8), length = word(table,position+12)
            guard length >= 12, let directory = read(offset,12), word(directory,0,big:true) == 0xfade0cc0 else { return nil }
            let entries = word(directory,8,big:true), span = word(directory,4,big:true)
            guard entries <= 32, span <= length, 12+entries*8 <= span,
                  let slots = read(offset+12,entries*8) else { return nil }
            for i in 0..<entries where word(slots,i*8,big:true) == 5 {
                let start = word(slots,i*8+4,big:true)
                guard start >= 12+entries*8, start+8 <= span, let block = read(offset+start,8),
                      word(block,0,big:true) == 0xfade7171 else { return nil }
                let bytes = word(block,4,big:true)
                guard bytes > 8, start+bytes <= span, let raw = read(offset+start+8,bytes-8) else { return nil }
                return plist(raw)
            }
        }
        return nil
    }
}
