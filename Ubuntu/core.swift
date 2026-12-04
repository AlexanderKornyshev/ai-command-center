import Foundation
enum Engine: String { case codex = "Codex", claude = "Claude Code" }
func L(_ s:String, _ args:CVarArg...) -> String { String(format:s,arguments:args) }
struct BuroError: Error { init(_ message:String) {} }
extension String { var trim:String { trimmingCharacters(in:.whitespacesAndNewlines) } }

@main struct Core {
    static func main() {
        do {
            guard let input = try JSONSerialization.jsonObject(with:FileHandle.standardInput.readDataToEndOfFile()) as? [String:Any] else { throw BuroError("") }
            let output = try handle(input)
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:output))
        } catch { exit(1) }
    }

    static func handle(_ input:[String:Any]) throws -> [String:Any] {
        if let mode = TeamMode(rawValue:input["mode"] as? String ?? "") {
            let first: Engine = input["codex"] as? Bool == true ? .codex : .claude
            return ["steps":mode.plan(first:first,limit:2).map{$0.map(\.rawValue)},
                    "style":OwnerReplyStyle.instructions,"schema":RoundDecision.schema]
        }
        if let text = input["decision"] as? String {
            let verdict = try RoundDecision(response:text)
            return ["agreement":verdict.agreement,"answer":verdict.conclusion]
        }
        guard let events = input["events"] as? [[String:Any]],
              let names = input["roles"] as? [String] else { throw BuroError("") }
        var review = NativeReview()
        for event in events { _ = review.observe(event) }
        _ = try review.receipt(Set(names))
        return ["session":review.session,"roles":review.roles,"results":review.results]
    }
}
