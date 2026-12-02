import Foundation

enum AgentApprovalPolicy: String, CaseIterable, Codable, Identifiable {
    case onRequest = "on-request"
    case automatic = "auto-review"
    case never

    var id: Self { self }
    var title: String {
        switch self {
        case .onRequest: return L("По запросу")
        case .automatic: return L("Подтверждать за меня")
        case .never: return L("Запретить запросы")
        }
    }
    var codexPolicy: String { self == .never ? "never" : "on-request" }
    var codexReviewer: String { self == .automatic ? "auto_review" : "user" }
}

enum AgentFileAccess: String, CaseIterable, Codable, Identifiable {
    case readOnly = "read-only"
    case workspace = "workspace-write"
    case planned = "planned-files"
    case full = "danger-full-access"

    var id: Self { self }
    var title: String {
        switch self {
        case .readOnly: return L("Только чтение")
        case .workspace: return L("Рабочая папка")
        case .planned: return L("Параллельная запись по файлам")
        case .full: return L("Полный доступ")
        }
    }
}

struct AgentRunAccess {
    let sandbox: AgentFileAccess
    let approvals: AgentApprovalPolicy
    let plansFiles: Bool

    init(writing: Bool, fullAccess: Bool = false, approvals: AgentApprovalPolicy = .never, plansFiles: Bool = false) {
        sandbox = writing ? (fullAccess ? .full : .workspace) : .readOnly
        self.approvals = approvals
        self.plansFiles = writing && !fullAccess && plansFiles
    }
}

extension Area {
    func approvalPolicy(for engine: Engine) -> AgentApprovalPolicy { approvalPolicies?[engine.rawValue] ?? .onRequest }

    mutating func setApprovalPolicy(_ policy: AgentApprovalPolicy, for engine: Engine) {
        var settings = approvalPolicies ?? [:]
        settings[engine.rawValue] = policy
        approvalPolicies = settings
    }
}

extension Card {
    func approvalPolicy(for engine: Engine, in area: Area?) -> AgentApprovalPolicy {
        approvalPolicies?[engine.rawValue] ?? area?.approvalPolicy(for: engine) ?? .onRequest
    }

    func fileAccess(for engine: Engine, writing: Bool) -> AgentFileAccess {
        guard writing else { return .readOnly }
        if let access = fileAccessOverrides?[engine.rawValue] { return access == .readOnly ? .planned : access }
        return defaultFileAccess ?? .planned
    }

    func runAccess(for engine: Engine, in area: Area, interactive: Bool, writing: Bool) -> AgentRunAccess {
        guard interactive else { return AgentRunAccess(writing:writing,plansFiles:true) }
        let access = fileAccess(for:engine,writing:writing)
        return AgentRunAccess(writing:writing,fullAccess:access == .full,
                              approvals:approvalPolicy(for:engine,in:area),plansFiles:access == .planned)
    }

    mutating func setFileAccess(_ access: AgentFileAccess, for engine: Engine) {
        var settings = fileAccessOverrides ?? [:]
        settings[engine.rawValue] = access
        fileAccessOverrides = settings
    }

    mutating func setApprovalPolicy(_ policy: AgentApprovalPolicy?, for engine: Engine) {
        var settings = approvalPolicies ?? [:]
        settings[engine.rawValue] = policy
        approvalPolicies = settings.isEmpty ? nil : settings
    }
}

enum ApprovalRequestID: Hashable {
    case number(Int)
    case string(String)

    init?(_ value: Any?) {
        if let number = value as? Int { self = .number(number) }
        else if let string = value as? String { self = .string(string) }
        else { return nil }
    }

    var value: Any {
        switch self {
        case .number(let number): return number
        case .string(let string): return string
        }
    }
}

struct AgentApproval: Identifiable {
    let id: ApprovalRequestID
    let token = UUID()
    let engine: Engine
    let title: String
    let reason: String?
    let details: String
    var untilTurnEnd = false
    var writeResources: RunResources = .folder("/")
    let reply: (Bool) -> Void
}

enum AgentApprovalEvent {
    case requested(AgentApproval)
    case resolved(ApprovalRequestID)
}

func approvalDetails(_ values: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
    return String(decoding: data, as: UTF8.self)
}
