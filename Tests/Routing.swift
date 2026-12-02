import Foundation

@main struct RoutingTests {
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:directory) }
        let store = Workspace(directory:directory,seed:false)
        var project = Project(name:"Routing",folder:directory.path)
        let architect = Area(name:"Architect",agent:"Ivan",kind:.custom,team:.rounds)
        project.areas.append(architect)
        let developer = project.areas.first { $0.kind == .development }!
        let source = Card(project:project.id,area:architect.id,title:"Publish the approved changes")
        let blocked = Card(project:project.id,area:architect.id,title:"Unavailable service")
        let note = CardDocument(name:"requirements.txt",size:5)
        precondition(store.change { board in
            board.projects = [project]
            board.cards = [source,blocked]
            board.cards[0].documents = [note]
        })
        let agents = Agents { job,_,_,prompt,writing,_ in
            if writing {
                precondition(prompt.contains("publish the verified version"))
                return "Published the verified version."
            }
            let answer = prompt.contains("Unavailable service")
                ? "Сам сделать не могу: доступ только для чтения."
                : "[HANDOFF:DEVELOPMENT]\nPlease publish the verified version."
            if job.responseSchema == RoundDecision.schema {
                return String(decoding:try JSONSerialization.data(withJSONObject:["agreement":true,"answer":answer,"difference":""]),as:UTF8.self)
            }
            return answer
        }
        func wait() async throws {
            for _ in 0..<500 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
            precondition(!agents.busy)
        }
        agents.launch(source,command:"Publish now",store:store)
        try await wait()
        let child = store.board.cards.first { $0.handoffRoot == source.id }!
        precondition(child.area == developer.id && child.lastRunSucceeded == true)
        precondition(child.documents?.map(\.id) == [note.id])
        precondition(store.workingCard(source.id)?.lastRunSucceeded != true)
        agents.launch(blocked,command:"Run this operation",store:store)
        try await wait()
        let restored = Workspace(directory:directory,seed:false)
        let failure = restored.workingCard(blocked.id)!
        precondition(failure.lastRunSucceeded == false && failure.stage == .inbox)
        precondition(restored.workingCard(child.id)?.lastRunSucceeded == true)
        precondition(AgentOutcome("Я не можу виконати це доручення.").blocked)
        precondition(!AgentOutcome("У повідомленні є слова «не можу виконати».").blocked)
        precondition(AgentOutcome("[BLOCKED]\nMissing access").blocked)
        precondition(!AgentOutcome("The file contains the text ‘I cannot complete’.").blocked)
        print("PASS developer handoff, originating task status, inherited documents, blocked outcome and persistence")
    }
}
