import Foundation
import Darwin

struct WriteScope: Hashable {
    let root: String

    init(folder: String) {
        root = Self.realPath(URL(fileURLWithPath:folder).standardizedFileURL.path)
    }

    func conflicts(with other: WriteScope) -> Bool {
        Self.contains(root,other.root) || Self.contains(other.root,root)
    }

    func contains(_ path: String) -> Bool { Self.contains(root,path) }

    private static func contains(_ prefix: String, _ path: String) -> Bool {
        let base = prefix.precomposedStringWithCanonicalMapping.lowercased()
        let candidate = path.precomposedStringWithCanonicalMapping.lowercased()
        return candidate == base || candidate.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    private static func realPath(_ path: String) -> String {
        if let resolved = realpath(path,nil) {
            defer { free(resolved) }
            return String(cString:resolved)
        }
        guard path != "/" else { return path }
        let url = URL(fileURLWithPath:path)
        return URL(fileURLWithPath:realPath(url.deletingLastPathComponent().path),isDirectory:true)
            .appendingPathComponent(url.lastPathComponent).path
    }
}
