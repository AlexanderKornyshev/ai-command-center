import Foundation

@main struct DeskRemovalTest {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = Workspace(directory:root,seed:false)
        let projects = root.appendingPathComponent("Exchange/Projects")
        var project = Project(name:"Общая доска",folder:"")
        project.folder = projects.appendingPathComponent(SharedDesk.hex(project.id)).path
        let area = Area(name:"Разработка",agent:"Разработчик",kind:.development)
        project.areas = [area]
        try FileManager.default.createDirectory(atPath:project.folder,withIntermediateDirectories:true)
        let file = URL(fileURLWithPath:project.folder).appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to:file)
        let personal = Project(name:"Личный",folder:root.path)
        let a = Card(project:project.id,area:area.id,title:"Первая")
        let b = Card(project:project.id,area:area.id,title:"Вторая")
        let c = Card(project:project.id,area:area.id,title:"В архиве")
        let d = Card(project:project.id,area:area.id,title:"Выполнение")
        precondition(store.change { $0.projects = [project,personal]; $0.cards = [a,b,c,d] })
        precondition(store.archiveCard(c.id) && store.archiveCard(b.id))
        try store.detach(personal.id,project:true,sharedOnly:true)
        precondition(store.board.projects.count == 2)
        store.draftImports[d.id] = 1
        do {
            try store.detach(project.id,project:true)
            preconditionFailure("Проект с активной загрузкой удалён")
        } catch { precondition(store.workingCard(d.id) != nil) }
        store.draftImports.removeValue(forKey:d.id)
        try store.detach(a.id,project:false)
        try store.detach(c.id,project:false)
        let reopened = Workspace(directory:root,seed:false)
        precondition(reopened.error == nil && reopened.workingCard(a.id) == nil)
        precondition(reopened.workingCard(d.id) != nil && reopened.archivedCard(c.id) == nil)
        let found = try reopened.archivedRows(project:nil,query:"архиве",limit:20,offset:0)
        precondition(found.isEmpty && reopened.archivedCard(b.id) != nil)
        try reopened.detach(project.id,project:true)
        let last = Workspace(directory:root,seed:false)
        precondition(last.error == nil && last.board.projects.map(\.id) == [personal.id])
        precondition(last.statisticsBoard().cards.isEmpty)
        let archived = try last.archivedRows(project:nil,query:"",limit:20,offset:0)
        precondition(archived.isEmpty)
        let rows = SharedDesk.snapshot(last,projects)
        precondition(rows.count == 3 && rows.values.allSatisfy{ $0["removed"] == "1" })
        let contents = try Data(contentsOf:file)
        precondition(contents == Data("keep".utf8))
        print("OK · удаление, архив, занятость, перезапуск, синхронизация, сохранность папки")
    }
}
