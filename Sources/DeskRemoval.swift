import AppKit

@MainActor extension Workspace {
    func confirmRemoval(_ id: UUID, project: Bool = false,
                        busy: (UUID) -> Bool = { _ in false }) {
        let all = statisticsBoard()
        let affected = all.cards.filter { project ? $0.project == id : $0.id == id }
        guard let owner = all.projects.first(where:{ $0.id == (project ? id : affected.first?.project) }) else { return }
        let name = project ? owner.name : affected.first?.title ?? ""
        let shared = isShared(owner) && UserDefaults.standard.bool(forKey:"accSharedDesk")
        let dialog = NSAlert()
        dialog.messageText = project ? "Убрать проект «\(name)» из Центра задач?" : "Удалить задачу «\(name)» из Центра задач?"
        let scope = shared ? " на Mac и Ubuntu" : ""
        let what = project ? "Проект и его задачи, включая архив (\(affected.count)), исчезнут из Центра\(scope)." :
            "Карточка вместе с перепиской исчезнет из Центра\(scope)."
        dialog.informativeText = what + " Папки, файлы, репозитории и исходные чаты сохранятся."
        dialog.addButton(withTitle:"Отмена")
        dialog.addButton(withTitle:project ? "Убрать проект" : "Удалить задачу").hasDestructiveAction = true
        guard dialog.runModal() == .alertSecondButtonReturn else { return }
        let current = statisticsBoard().cards.filter { project ? $0.project == id : $0.id == id }
        guard Set(current.map(\.id)) == Set(affected.map(\.id)),
              current.allSatisfy({ $0.project == owner.id && !busy($0.id) }) else {
            error = "Задачи изменились или ещё выполняются. Проверьте доску."
            return
        }
        do { try detach(id,project:project) }
        catch { self.error = error.localizedDescription }
    }

    func askToRename(_ id: UUID) {
        guard let card = workingCard(id) else { return }
        let dialog = NSAlert()
        dialog.messageText = "Название задачи"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:330,height:24))
        field.stringValue = card.title
        dialog.accessoryView = field
        dialog.addButton(withTitle:"Сохранить")
        dialog.addButton(withTitle:"Отмена")
        dialog.window.initialFirstResponder = field
        if dialog.runModal() == .alertFirstButtonReturn { _ = renameCard(id,title:field.stringValue) }
    }
}
