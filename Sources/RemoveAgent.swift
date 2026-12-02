import SwiftUI

struct RemoveAgent: View {
    @ObservedObject var store: Workspace
    let project: Project
    let agent: Area
    let removed: () -> Void
    @Environment(\.dismiss) var dismiss
    @ViewState var destination: UUID?
    @ViewState var issue = ""
    var affected: [Card] { store.board.cards.filter { $0.project == project.id && $0.area == agent.id } }
    var others: [Area] { project.areas.filter { $0.id != agent.id } }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack { Portrait(key:agent.photo,size:44); Text(L("Удалить агента «%@»?",agent.agent)).font(.title2.bold()) }
            Text(L("Из проекта будет удалён профиль «%@» вместе с его настройками и промптами.",agent.name))
            if !affected.isEmpty {
                Text(L("Задач для передачи: %d. Их этапы, история и результаты сохранятся.",affected.count))
                if others.isEmpty { Text(L("Сначала добавь агента, которому можно передать задачи.")).foregroundStyle(Color.muted) }
                else {
                    Picker(L("Передать задачи"),selection:$destination) {
                        Text(L("Выбери агента")).tag(nil as UUID?)
                        ForEach(others) { Text($0.agent + " · " + $0.name).tag(Optional($0.id)) }
                    }
                }
            }
            if affected.contains(where:{ $0.running == true }) { Text(L("Дождись завершения активных запусков.")).foregroundStyle(Color.muted) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack { Spacer(); Button(L("Отмена")){ dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Удалить агента"),role:.destructive){
                    do { try store.removeAgent(agent.id,projectID:project.id,transferTo:destination); removed(); dismiss() }
                    catch { issue = error.localizedDescription }
                }.disabled((!affected.isEmpty && destination == nil) || affected.contains { $0.running == true })
            }
        }.padding(22).frame(width:460)
    }
}
