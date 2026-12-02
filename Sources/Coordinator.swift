import Foundation
import Combine

enum CoordinatorBlocker: Equatable {
    case card(UUID), record(URL)
}

struct CoordinatorWait {
    let since: Date
    let detail: String
    let blocker: CoordinatorBlocker?
}

struct CoordinatorRun: Identifiable {
    let card: Card
    let runID: UUID?
    let batchDate: Date?
    let stage: Stage
    let wait: CoordinatorWait?
    let started: Date?
    let detail: String?
    let resources: RunResources?
    let scheduled: Bool
    let stopping: Bool
    var id: UUID { card.id }
}

@MainActor final class Coordinator: ObservableObject {
    struct Snapshot {
        var previousProcesses: [Int32] = []
        var processIssue: String?
        var checkedAt: Date?
    }

    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var checking = false

    func monitor(store: Workspace, agents: Agents) async {
        while !Task.isCancelled {
            await refresh(store:store,agents:agents)
            do { try await Task.sleep(for:.seconds(15)) }
            catch { return }
        }
    }

    func refresh(store: Workspace, agents: Agents, release record: URL? = nil) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let directory = store.file.deletingLastPathComponent()
        let scan = await Task.detached(priority:.utility) {
            let previous = RunProcess.previous(in:directory)
            return Snapshot(previousProcesses:previous.live,processIssue:previous.issue,checkedAt:Date())
        }.value
        snapshot = scan
        agents.coordinatorRecheck(store,recover:true)
    }
}
