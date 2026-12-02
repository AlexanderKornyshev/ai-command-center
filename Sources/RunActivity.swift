import SwiftUI

struct RunWorkerActivity: Equatable, Identifiable {
    let engine: Engine
    let model: String?
    let detail: String
    let date: Date
    var id: Engine { engine }
}

enum AgentActivityStage {
    static var analysis: String { L("Анализирует запрос") }
    static var answer: String { L("Готовит результат") }

    static func claude(tool: String, input: [String:Any]? = nil) -> String {
        switch tool {
        case "Read":
            let stage = L("Читает файлы")
            return (input?["file_path"] as? String).map { stage + " · " + brief(($0 as NSString).lastPathComponent) } ?? stage
        case "Glob", "Grep": return L("Ищет по проекту")
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return L("Изменяет файлы")
        case "Bash": return L("Выполняет команду")
        case "WebFetch", "WebSearch": return L("Ищет в интернете")
        default: return L("Инструмент · ") + brief(tool)
        }
    }

    static func codex(item: String, actions: [[String:Any]]? = nil) -> String? {
        switch item {
        case "reasoning": return analysis
        case "command_execution", "commandExecution":
            switch actions?.first?["type"] as? String {
            case "read":
                let stage = L("Читает файлы")
                return (actions?.first?["name"] as? String).map { stage + " · " + brief($0) } ?? stage
            case "listFiles", "search": return L("Ищет по проекту")
            default: return L("Выполняет команду")
            }
        case "file_change", "fileChange": return L("Изменяет файлы")
        case "web_search", "webSearch": return L("Ищет в интернете")
        case "mcp_tool_call", "mcpToolCall", "dynamicToolCall", "collab_tool_call": return L("Работает с инструментом")
        case "agent_message", "agentMessage": return answer
        case "plan", "todo_list": return L("Готовит план")
        default: return nil
        }
    }

    static func brief(_ text: String) -> String {
        let line = text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        return line.count > 160 ? String(line.prefix(159)) + "…" : line
    }
}

struct RunActivityView: View {
    let status: String
    let workers: [RunWorkerActivity]
    let recent: [RunWorkerActivity]
    let isWorking: Bool

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Image(systemName:isWorking ? "waveform.path" : "clock")
                    .foregroundStyle(Color.agentName)
                Text(L("Обработка запроса")).font(.subheadline.weight(.semibold))
                Spacer(minLength:6)
                if isWorking { ProgressView().controlSize(.small).accessibilityHidden(true) }
            }
            Text(status).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            ForEach(workers) { worker in
                VStack(alignment:.leading,spacing:3) {
                    Text(worker.engine.rawValue + " · " + (worker.model ?? L("По умолчанию CLI")))
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(worker.detail).font(.callout).fixedSize(horizontal:false,vertical:true)
                }
            }
            if let last = recent.last {
                Divider()
                let earlier = recent.filter { event in !workers.contains(event) }
                ForEach(Array(earlier.suffix(2).enumerated()),id:\.offset) { _, event in
                    Text(event.engine.rawValue + " · " + event.detail)
                        .font(.caption).foregroundStyle(Color.muted).lineLimit(1)
                }
                TimelineView(.periodic(from:last.date,by:1)) { context in
                    Text(L("Последнее событие %@ назад",RunDuration.text(context.date.timeIntervalSince(last.date))))
                        .font(.caption).monospacedDigit().foregroundStyle(Color.muted)
                }
            }
        }
        .padding(12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(Color.agentName.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
        .overlay(alignment:.leading) {
            Capsule().fill(Color.agentName.opacity(0.65)).frame(width:3).padding(.vertical,8)
        }
        .accessibilityElement(children:.contain)
        .accessibilityIdentifier("chat-run-activity")
    }
}
