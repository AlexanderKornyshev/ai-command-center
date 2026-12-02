import Foundation
import Security

@main struct RemoteMobileFixture {
    @MainActor static func main() async throws {
        let arguments = CommandLine.arguments
        let root = URL(fileURLWithPath:arguments[1])
        let base = URL(string:arguments[2])!
        let service = arguments[4]
        let defaults = UserDefaults(suiteName:service)!
        defer {
            defaults.removePersistentDomain(forName:service)
            SecItemDelete([kSecClass:kSecClassGenericPassword,kSecAttrService:service + ":" + base.absoluteString] as CFDictionary)
        }
        let project = Project(name:"Тест удалённого доступа",folder:root.path)
        var card = Card(project:project.id,area:project.areas[1].id,title:"Карточка для Android")
        card.draft = "Незавершённый черновик на Mac"
        var store = Workspace(directory:root,seed:false)
        precondition(store.change { $0.projects = [project]; $0.cards = [card] })
        var agents = makeAgents()
        var remote = RemoteMobile(base:base,defaults:defaults,storage:service)
        remote.attach(store:store,agents:agents)
        await remote.register(arguments[3])
        guard remote.registered else { throw BuroError(remote.issue ?? "Mac не зарегистрирован") }
        try await wait("Mac не подключился к relay") { remote.online }
        await remote.issueInvitation()
        guard let link = remote.pairingLink else { throw BuroError(remote.issue ?? "Не получен код") }
        line(link)

        while let command = await Task.detached(operation:{ readLine() }).value {
            switch command {
            case "approve":
                await remote.refresh()
                guard let device = remote.devices.first else { throw BuroError("Нет запроса телефона") }
                line(device.fingerprint ?? "")
                await remote.approve(device)
                guard remote.devices.first?.approved == true else { throw BuroError(remote.issue ?? "Телефон не подтверждён") }
                line("approved")
            case "restart":
                try await wait("Тестовые поручения ещё выполняются") { !agents.busy }
                remote.setEnabled(false)
                store = Workspace(directory:root,seed:false)
                agents = makeAgents()
                remote = RemoteMobile(base:base,defaults:defaults,storage:service)
                remote.attach(store:store,agents:agents)
                remote.setEnabled(true)
                try await wait("Mac не восстановил связь после перезапуска") { remote.online }
                line("restarted")
            case "revoke":
                await remote.refresh()
                guard let device = remote.devices.first else { throw BuroError("Нет телефона для отзыва") }
                await remote.revoke(device)
                guard remote.devices.isEmpty else { throw BuroError(remote.issue ?? "Доступ не отозван") }
                line("revoked")
            case "quit":
                remote.setEnabled(false)
                return
            default: break
            }
        }
    }

    @MainActor private static func makeAgents() -> Agents {
        Agents { job,engine,_,prompt,_,_ in
            if prompt.contains("Вызвать подтверждение") && !prompt.contains("Уточнение с телефона") {
                let decision = DispatchSemaphore(value:0)
                job.onApproval(.requested(AgentApproval(id:.number(1),engine:engine,title:"Доступ к тестовому файлу",
                                                        reason:nil,details:"Файл из тестовой папки") { allow in
                    if allow { decision.signal() }
                }))
                guard decision.wait(timeout:.now()+8) == .success else { throw BuroError("Решение не получено") }
            }
            return "Поручение выполнено"
        }
    }

    @MainActor private static func wait(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for:.milliseconds(25))
        }
        throw BuroError(message)
    }

    private static func line(_ value: String) {
        FileHandle.standardOutput.write(Data((value + "\n").utf8))
    }
}
