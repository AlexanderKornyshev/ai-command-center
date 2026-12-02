import Foundation
import Darwin

extension Data {
    func writeAtomically(to destination: URL) throws {
        do {
            try write(to:destination,options:.atomic)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteNoPermissionError &&
            (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.domain == NSPOSIXErrorDomain &&
            (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(EPERM) {
            // Foundation can stage the replacement in the system temp directory.
            let attributes = try? FileManager.default.attributesOfItem(atPath:destination.path)
            if let type = attributes?[.type] as? FileAttributeType, type != .typeRegular { throw error }
            try writeReplacingFile(at:destination,mode:attributes?[.posixPermissions] as? Int)
        }
    }

    func writeReplacingFile(at destination: URL, mode: Int?) throws {
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".buro-" + UUID().uuidString)
        try write(to:temporary,options:.withoutOverwriting)
        defer { try? FileManager.default.removeItem(at:temporary) }
        if let mode {
            try FileManager.default.setAttributes([.posixPermissions:mode],ofItemAtPath:temporary.path)
        }
        guard rename(temporary.path,destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
        }
    }
}
