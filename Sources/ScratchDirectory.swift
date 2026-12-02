import Foundation

enum ScratchDirectory {
    static var root: URL {
        // Darwin can return the system temp directory even when TMPDIR is set in a sandboxed process.
        if let path = ProcessInfo.processInfo.environment["TMPDIR"], path.hasPrefix("/") {
            return URL(fileURLWithPath:path,isDirectory:true)
        }
        return FileManager.default.temporaryDirectory
    }
}
