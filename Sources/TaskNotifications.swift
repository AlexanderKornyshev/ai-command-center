import SwiftUI
import AppKit
import UserNotifications

enum TaskAlert: Equatable {
    case review, stopped, approval

    static func status(_ card: Card, needsApproval: Bool) -> Self? {
        if needsApproval || card.ubuntuJob?.state == "waiting_confirmation" || card.stage == .awaitingAnswer {
            return .approval
        }
        guard card.ubuntuJob == nil, card.running != true else { return nil }
        if card.stage == .review {
            // A reviewed REPAIR or BLOCK is still a review, not a transport failure.
            if card.lastRunSucceeded == false, card.activity.last?.ubuntuReceipt?.proof == nil { return .stopped }
            return .review
        }
        return card.stage == .inbox && card.lastRunSucceeded == false ? .stopped : nil
    }
    var title: String {
        switch self {
        case .review: return L("Задача готова к проверке")
        case .stopped: return L("Задача остановилась с ошибкой")
        case .approval: return L("Требуется подтверждение")
        }
    }
}

@MainActor final class TaskNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = TaskNotifications()
    @Published var openID: UUID?

    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options:[.alert,.sound]) { _,_ in }
    }
    func send(_ alert: TaskAlert, id: UUID) {
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = L("Откройте карточку в Центре задач ИИ.")
        content.sound = .default
        content.userInfo = ["card":id.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:id.uuidString,content:content,trigger:nil)) { _ in }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse,
                                             withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["card"] as? String
        if let id, let card = UUID(uuidString:id), response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in
                NSApp.activate(ignoringOtherApps:true)
                if let window = NSApp.windows.first(where:{ $0.title == "AI - Command Center" }) {
                    window.deminiaturize(nil)
                    window.makeKeyAndOrderFront(nil)
                }
                self.openID = card
            }
        }
        completionHandler()
    }
}

struct TaskStatusObserver: View {
    @ObservedObject var store: Workspace
    @ObservedObject var agents: Agents
    private var statuses: [UUID:TaskAlert] {
        var result: [UUID:TaskAlert] = [:]
        for card in store.board.cards {
            result[card.id] = TaskAlert.status(card,needsApproval:agents.approvals[card.id]?.isEmpty == false)
        }
        return result
    }
    var body: some View {
        Color.clear.frame(width:0,height:0)
            .onChange(of:statuses) { old, new in
                for (id,event) in new where event != old[id] {
                    TaskNotifications.shared.send(event,id:id)
                }
            }
            .background {
                ForEach(store.board.cards.filter { $0.ubuntuJob != nil }) { card in
                    UbuntuObserver(store:store,card:card)
                }
            }
    }
}
