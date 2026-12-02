import Foundation
import Darwin

// The gate lets the child do agent work only after its process group was recorded on disk.
struct RunProcess {
    static let instance = UUID().uuidString
    let gate: URL
    let directory: URL
    let record: URL

    init(directory: URL, temporary: URL) throws {
        self.directory = directory.appendingPathComponent("run-processes",isDirectory:true)
        try FileManager.default.createDirectory(at:self.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        gate = temporary.appendingPathComponent("started")
        record = self.directory.appendingPathComponent(Self.instance + "-" + UUID().uuidString)
    }

    func wrap(_ process: Process) {
        let executable = process.executableURL!.path
        process.executableURL = URL(fileURLWithPath:"/bin/sh")
        process.arguments = ["-c", """
        while [ ! -f "$1" ]; do
            [ "$PPID" = "$2" ] || exit 125
            /bin/sleep 0.02
        done
        shift 2
        exec "$@"
        ""","buro-run",gate.path,String(getpid()),executable] + (process.arguments ?? [])
    }

    func authorize(_ process: Process) throws {
        let pid = process.processIdentifier
        guard getpgid(pid) == pid else { throw BuroError(L("Не удалось выделить отдельную группу процессов для запуска.")) }
        try Data(String(pid).utf8).writeAtomically(to:record)
        try Data().writeAtomically(to:gate)
    }

    func removeIfStopped(pid: pid_t) {
        if !Self.groupExists(pid) { try? FileManager.default.removeItem(at:record) }
    }

    static func groupExists(_ pid: pid_t) -> Bool { pid > 1 && (kill(-pid,0) == 0 || errno == EPERM) }

    static func previousWriter(in directory: URL) -> Bool {
        let result = previous(in:directory)
        return !result.live.isEmpty || result.issue != nil
    }

    static func previous(in directory: URL) -> (live: [pid_t], issue: String?) {
        let leases = directory.appendingPathComponent("run-processes",isDirectory:true)
        let files: [URL]
        do { files = try FileManager.default.contentsOfDirectory(at:leases,includingPropertiesForKeys:nil) }
        catch let error as NSError where missing(error) { return ([],nil) }
        catch { return ([],L("Не удалось прочитать сведения о предыдущих запусках")) }
        var live: Set<pid_t> = []
        var issue: String?
        for record in files where !record.lastPathComponent.hasPrefix(".") && !record.lastPathComponent.hasPrefix(instance + "-") {
            do {
                let text = try String(contentsOf:record,encoding:.utf8)
                guard let pid = pid_t(text), pid > 1 else {
                    issue = L("Повреждена запись о процессе предыдущего запуска")
                    continue
                }
                if kill(-pid,0) == 0 || errno == EPERM { live.insert(pid) }
                else if errno == ESRCH { try? FileManager.default.removeItem(at:record) }
                else { issue = L("Не удалось проверить процесс предыдущего запуска · PID %d",pid) }
            } catch let error as NSError where missing(error) { continue }
            catch { issue = L("Не удалось прочитать запись о процессе предыдущего запуска") }
        }
        return (live.sorted(),issue)
    }

    private static func missing(_ error: NSError) -> Bool {
        error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError,NSFileReadNoSuchFileError].contains(error.code)
    }
}
