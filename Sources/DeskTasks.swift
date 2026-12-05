import Foundation

struct DeskRunState: Equatable {
    let active: Set<UUID>
    let queued: Set<UUID>
    let awaiting: Set<UUID>
    let displayingProgress: Set<UUID>

    func stage(for card: Card) -> Stage {
        if let job = card.ubuntuJob { return job.stage }
        if card.stage == .awaitingAnswer || awaiting.contains(card.id) { return .awaitingAnswer }
        if queued.contains(card.id) || (card.stage == .active && !active.contains(card.id)) { return .queued }
        return card.stage
    }
}

enum DeskTaskScope: Hashable {
    case project(UUID), area(UUID)
}

struct DeskLane {
    var rows: [Int] = []
    var unread = 0
    var working = false
    var count: Int { rows.count }
    var isEmpty: Bool { rows.isEmpty }
}

/// Shared task rows for all board scopes. Switching filters looks up pre-sorted row numbers.
final class DeskTaskIndex {
    private let cards: [Card]
    private let runs: DeskRunState
    private var scopes: [DeskTaskScope:[Stage:DeskLane]] = [:]
    private(set) var totals: [UUID:Int] = [:]
    private(set) var reviewIDs: [UUID:Set<UUID>] = [:]
    private(set) var statuses: [UUID:ProjectStatus] = [:]
    private(set) var agentLoads: [UUID:AgentLoad] = [:]
    private(set) var waiting: [Int] = []
    private(set) var starred: [Int] = []

    init(board: Board, runs: DeskRunState, anchors: [UUID:Date]) {
        cards = board.cards
        self.runs = runs
        let recent = cards.indices.sorted { cards[$0].updated > cards[$1].updated }
        var reviewDates: [Int:Date] = [:]
        for row in recent {
            let card = cards[row]
            let stage = runs.stage(for:card)
            if card.starredAt != nil { starred.append(row) }
            if stage == .awaitingAnswer { waiting.append(row) }
            if stage == .active { statuses[card.project] = .running }
            guard card.onWorkingBoard else { continue }
            totals[card.project,default:0] += 1
            let unread = stage == .review && card.unreadResultID != nil
            if card.unreadResultID != nil && statuses[card.project] != .running { statuses[card.project] = .unreadResult }
            if stage == .review {
                reviewIDs[card.project,default:[]].insert(card.id)
                reviewDates[row] = Desk.reviewDate(card,anchors:anchors)
            }
            let working = runs.displayingProgress.contains(card.id)
            append(row,stage:stage,scope:.project(card.project),unread:unread,working:working)
            append(row,stage:stage,scope:.area(card.area),unread:unread,working:working)
            agentLoads[card.area,default:AgentLoad()].include(card,stage:stage)

        }
        if !reviewDates.isEmpty {
            for scope in Array(scopes.keys) {
                guard let review = scopes[scope]?[.review]?.rows else { continue }
                let pinned = review.compactMap { row in reviewDates[row].map { (row:row,date:$0) } }
                    .sorted { $0.date > $1.date }.map(\.row)
                if !pinned.isEmpty {
                    scopes[scope]?[.review]?.rows = pinned + review.filter { reviewDates[$0] == nil }
                }
            }
        }
        starred.sort { (cards[$0].starredAt ?? .distantPast) > (cards[$1].starredAt ?? .distantPast) }
    }

    private func append(_ row: Int, stage: Stage, scope: DeskTaskScope, unread: Bool, working: Bool) {
        scopes[scope,default:[:]][stage,default:DeskLane()].rows.append(row)
        if unread { scopes[scope]?[stage]?.unread += 1 }
        if working { scopes[scope]?[stage]?.working = true }
    }

    subscript(row: Int) -> Card { cards[row] }

    func groups(_ scope: DeskTaskScope) -> [Stage:DeskLane] { scopes[scope] ?? [:] }

    func groups(_ scope: DeskTaskScope, matching matches: (Card) -> Bool) -> [Stage:DeskLane] {
        groups(scope).mapValues { lane in
            var filtered = DeskLane()
            for row in lane.rows {
                let card = cards[row]
                guard matches(card) else { continue }
                filtered.rows.append(row)
                if card.unreadResultID != nil, runs.stage(for:card) == .review { filtered.unread += 1 }
                if runs.displayingProgress.contains(card.id) { filtered.working = true }
            }
            return filtered
        }
    }
}
