/// Identifies the running JerkTok code, independent of the host's version,
/// bundle identifier, install name and any changes made while signing.
enum JTRelease {
    static let version = "1.0.0"
    static let build = "5.1"
    static let name = "JerkTok " + version
    static let label = name + " (" + build + ")"
}
