import Foundation

/// Explicit opt-in for text-only Claude tasks. No model text counts as lifecycle evidence.
struct NativeReview {
    var session = ""
    var roles: [String:String] = [:]
    var runs: [String:String] = [:]
    var tools: [String:String] = [:]
    var results: [String:String] = [:]
    var invalid = false
    var completed = false

    static func requested(_ prompt: String) throws -> Set<String> {
        guard prompt.trim.hasPrefix("[roles:") else { return [] }
        let pieces = prompt.components(separatedBy:"[roles:")
        guard pieces.count > 1 else { return [] }
        guard pieces.count == 2, let end = pieces[1].firstIndex(of:"]") else {
            throw BuroError("Expected one [roles:name,name] list")
        }
        let names = pieces[1][..<end].components(separatedBy:",").map { $0.trim }
        guard !names.contains(""), Set(names).count == names.count else { throw BuroError("Invalid review roles") }
        return Set(names)
    }

    mutating func observe(_ event: [String:Any]) -> String? {
        func field(_ key:String) -> String { (event[key] as? String ?? "").trim }
        let type = field("type"), subtype = field("subtype"), sid = field("session_id")
        if type == "system" && subtype == "init" {
            if completed || sid.isEmpty || (!session.isEmpty && session != sid) { invalid = true }
            session = sid
        }
        if type == "result" {
            if completed || session.isEmpty || sid != session || subtype != "success" ||
                event["is_error"] as? Bool != false { invalid = true }
            completed = true
        }
        guard type == "system", ["task_started","task_notification"].contains(subtype) else { return nil }
        let id = field("task_id"), run = field("run_id"), tool = field("tool_use_id")
        guard !completed, !session.isEmpty, sid == session, !id.isEmpty, !run.isEmpty, !tool.isEmpty else {
            invalid = true
            return nil
        }
        if subtype == "task_started" {
            let role = field("subagent_type")
            guard field("task_type") == "local_agent", event["spawn_depth"] as? Int == 1,
                  !role.isEmpty, roles[id] == nil, !roles.values.contains(role),
                  !runs.values.contains(run), !tools.values.contains(tool) else { invalid = true; return nil }
            roles[id] = role
            runs[id] = run
            tools[id] = tool
            return role + " · " + id
        }
        guard let role = roles[id], runs[id] == run, tools[id] == tool, results[id] == nil,
              field("status") == "completed", !field("summary").isEmpty else { invalid = true; return nil }
        results[id] = field("summary")
        return role + " · " + id + " · completed"
    }

    func receipt(_ expected: Set<String>) throws -> String {
        guard !invalid, completed, !session.isEmpty, !expected.isEmpty,
              Set(roles.values) == expected, Set(results.keys) == Set(roles.keys) else {
            throw BuroError("Native review incomplete or inconsistent. Check roles and CLI events.")
        }
        return (["Claude · " + session] + roles.keys.sorted().map { roles[$0]! + " · " + $0 + " · completed" }).joined(separator:"\n")
    }
}
