import Foundation

final class ClaudeApprovalChannel {
    private let writer: JSONLineWriter
    private let replies = DispatchQueue(label:"buro.claude.approvals")
    private weak var job: Job?
    private let isolatedShell: Bool

    init(input: FileHandle, job: Job, isolatedShell: Bool) throws {
        writer = try JSONLineWriter(input)
        self.job = job
        self.isolatedShell = isolatedShell
    }

    func send(_ prompt: String) throws {
        try writer.send(["type":"user","message":["role":"user","content":prompt],
                         "parent_tool_use_id":NSNull(),"session_id":""])
    }

    func close() { writer.close() }

    func consume(_ line: Data) -> Bool {
        guard let message = try? JSONSerialization.jsonObject(with:line) as? [String:Any],
              let type = message["type"] as? String else { return false }
        if type == "result" { return true }
        guard let job, let id = message["request_id"] as? String else { return false }
        if type == "control_cancel_request" {
            job.onApproval(.resolved(.string(id)))
        } else if type == "control_request", let request = message["request"] as? [String:Any] {
            let input = request["input"] as? [String:Any]
            let tool = request["tool_name"] as? String
            let reply: (Bool) -> Void = { [writer, replies, weak job] allow in
                replies.async {
                    guard job?.isCancelled == false else { return }
                    let decision: [String:Any]
                    if allow, let input {
                        decision = ["behavior":"allow","updatedInput":input]
                    } else {
                        decision = ["behavior":"deny","message":"Владелец не разрешил это действие."]
                    }
                    let response: [String:Any] = ["subtype":"success","request_id":id,"response":decision]
                    do { try writer.send(["type":"control_response","response":response]) }
                    catch { job?.cancel() }
                }
            }
            if request["subtype"] as? String == "can_use_tool", let input, let tool {
                let reason = request["title"] as? String ?? request["description"] as? String ?? request["blocked_path"] as? String
                job.onApproval(.requested(AgentApproval(id:.string(id),engine:.claude,title:tool,
                                                        reason:reason,details:approvalDetails(input),
                                                        writeResources:writeResources(tool,input:input),
                                                        reply:reply)))
            } else {
                reply(false)
            }
        }
        return false
    }

    private func writeResources(_ tool: String, input: [String:Any]) -> RunResources {
        switch tool {
        case "Read", "Glob", "Grep", "WebFetch", "WebSearch": return RunResources()
        case "Bash" where isolatedShell: return RunResources()
        case "Edit", "Write":
            guard let path = input["file_path"] as? String, path.hasPrefix("/"),
                  !path.utf8.contains(0), !path.split(separator:"/").contains("..") else { return .folder("/") }
            return .folder(path)
        default: return .folder("/")
        }
    }
}
