import Foundation

enum LameCheck {
    /// Version string of the statically linked libmp3lame (e.g. "3.100").
    static var version: String {
        guard let p = get_lame_version() else { return "unknown" }
        return String(cString: p)
    }
}
