import Foundation

/// Only projects in the dedicated shared workspace participate. No run requests
/// or file permissions travel across the exchange.
@MainActor enum SharedDesk {
    typealias Rows = [String:[String:String]]
    static var base: Rows?
    static var modified: Date?
    static var lastError: String?
    nonisolated static func hex(_ id:UUID) -> String { id.uuidString.lowercased().replacingOccurrences(of:"-",with:"") }
    static func uuid(_ s:String) -> UUID? {
        guard s.count == 32 else { return nil }
        var a=Array(s)
        for i in [20,16,12,8] { a.insert("-",at:i) }
        return UUID(uuidString:String(a))
    }
    static func link(_ s:String) -> URL? {
        guard s.range(of:#"^(https://github\.com/[A-Za-z0-9_-]+/[A-Za-z0-9._-]+/issues/[0-9]+|https://chatgpt\.com/c/[a-fA-F0-9-]{36}|codex://threads/[a-fA-F0-9-]{36})$"#,options:.regularExpression) != nil else {return nil}
        return URL(string:s)
    }
    static let stages:[String:Stage]=["inbox":.inbox,"ready":.queued,"review":.review,"done":.done]
    static func snapshot(_ store:Workspace, _ root:URL) -> Rows {
        var rows=Rows()
        let board=store.statisticsBoard()
        for project in board.projects where project.folder == root.appendingPathComponent(hex(project.id)).path {
            let pid=hex(project.id)
            rows["p"+pid]=["name":project.name]
            for c in board.cards where c.project == project.id {
                let k="c"+hex(c.id)
                let area=project.areas.first{$0.id == c.area}
                var r=["pid":pid,"title":c.title,"area":area?.kind == .development ? "Разработка":"Редакция",
                       "stage":stages.first{$0.value == c.stage}?.key ?? "review",
                       "archive":c.archivedAt == nil ? "0":"1","star":c.starredAt == nil ? "0":"1",
                       "ref":c.reference,"link":link(c.source)?.absoluteString ?? ""]
                if let e=c.activity.last(where:{$0.label=="Codex" || $0.label=="Claude Code"}) {
                    r["mac"]=e.label+" · "+String(e.text.prefix(30000))
                }
                rows[k]=r
            }
        }
        for key in store.sharedRemovals { rows[key] = ["removed":"1"] }
        return rows
    }
    static func tick(_ store:Workspace, _ agents:Agents) {
        guard UserDefaults.standard.bool(forKey:"accSharedDesk"), !agents.busy, agents.pendingCount==0 else{return}
        do { try sync(store); lastError=nil }
        catch {
            if lastError != error.localizedDescription {store.error="Ошибка обмена досками. "+error.localizedDescription}
            lastError=error.localizedDescription
        }
    }
    static func sync(_ store:Workspace) throws {
        let fm=FileManager.default
        let root=store.file.deletingLastPathComponent().appendingPathComponent("Exchange")
        let projects=root.appendingPathComponent("Projects")
        let rowsFile=root.appendingPathComponent("rows.json"), saved=root.appendingPathComponent("mac-base.json")
        guard fm.fileExists(atPath:rowsFile.path) else{return}
        let stamp=try rowsFile.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        let local=snapshot(store,projects)
        if base==local,stamp==modified { return }
        if base==nil && fm.fileExists(atPath:saved.path) {base=try JSONDecoder().decode(Rows.self,from:Data(contentsOf:saved))}
        let old=base ?? Rows()
        guard let script=Bundle.main.url(forResource:"exchange",withExtension:"py") else{throw BuroError("Нет компонента обмена.")}
        let p=Process(),input=Pipe(),output=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
        p.arguments=["-I",script.path]
        p.standardInput=input;p.standardOutput=output;p.standardError=FileHandle.nullDevice
        var outgoing=local
        for (k,r) in old where k.hasPrefix("c") && local[k]==nil {
            if let pid=r["pid"], local["p"+pid]?["removed"]=="1" {continue}
            outgoing[k]=["archive":"1"]
        }
        let payload=try JSONSerialization.data(withJSONObject:["base":old,"local":outgoing])
        try p.run()
        try input.fileHandleForWriting.write(contentsOf:payload)
        try input.fileHandleForWriting.close()
        let data=output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0,let response=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              var rows=response["rows"] as? Rows else { throw BuroError("Некорректный ответ хранилища.") }
        for (k,r) in rows where r["removed"] == "1" {
            guard let id=uuid(String(k.dropFirst())), k.hasPrefix("p") || k.hasPrefix("c") else { continue }
            if !store.sharedRemovals.contains(k) {
                try store.detach(id,project:k.hasPrefix("p"),sharedOnly:true)
            }
        }
        rows=rows.filter { $0.value["removed"] != "1" && !store.sharedRemovals.contains($0.key) }
        var folders=[String:String]()
        for k in rows.keys where k.hasPrefix("p") {
            let slug=String(k.dropFirst())
            guard uuid(slug) != nil else{continue}
            let path=projects.appendingPathComponent(slug)
            try fm.createDirectory(at:path,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            folders[slug]=path.path
        }
        for (k,row) in rows where k.hasPrefix("c") && local[k]?["archive"]=="1" && row["archive"]=="0" {
            if let id=uuid(String(k.dropFirst())) { _ = try store.restoreCard(id) }
        }
        let ok=store.change { board in
            for pid in folders.keys.sorted() {
                guard let id=uuid(pid),let name=rows["p"+pid]?["name"],let folder=folders[pid] else{continue}
                if let i=board.projects.firstIndex(where:{$0.id==id}) {
                    if board.projects[i].folder==folder {board.projects[i].name=name}
                } else {
                    var project=Project(name:name,folder:folder)
                    project.id=id
                    project.areas=[Area(name:"Разработка",agent:"Разработчик",kind:.development),
                                   Area(name:"Редакция",agent:"Редактор",kind:.marketing)]
                    for i in project.areas.indices {
                        project.areas[i].defaultEngine = .claude
                        project.areas[i].team = .sequence
                        for e in Engine.allCases {project.areas[i].setApprovalPolicy(.never,for:e)}
                    }
                    board.projects.append(project)
                }
            }
            for k in rows.keys.sorted() where k.hasPrefix("c") {
                guard let r=rows[k],let id=uuid(String(k.dropFirst())),let pid=r["pid"],
                      let project=board.projects.first(where:{hex($0.id)==pid && $0.folder==folders[pid]}),
                      let area=project.areas.first(where:{($0.kind == .development)==(r["area"]=="Разработка")}),
                      let title=r["title"] else{continue}
                let index=board.cards.firstIndex(where:{$0.id==id})
                if index==nil && r["archive"]=="1" {continue}
                var c=index.map{board.cards[$0]} ?? Card(project:project.id,area:area.id,title:title)
                if index==nil {
                    c.id=id;c.engine = .claude;c.fileEdits=false;c.team = .sequence
                    for e in Engine.allCases { c.setFileAccess(.readOnly,for:e) }
                }
                c.project=project.id;c.area=area.id;c.title=title
                c.reference=r["ref"] ?? ""
                if let url=link(r["link"] ?? "") { c.source=url.absoluteString }
                if local[k]?["stage"] != r["stage"] { c.stage=stages[r["stage"] ?? ""] ?? .inbox }
                if r["star"]=="1" {c.starredAt=c.starredAt ?? Date()} else {c.starredAt=nil}
                c.sharedUbuntuAnswer=r["ubuntu"]
                if let index {board.cards[index]=c} else {board.cards.append(c)}
            }
        }
        guard ok else {throw BuroError("Доска не сохранена.")}
        for (k,r) in rows where k.hasPrefix("c") && r["archive"]=="1" {
            if let id=uuid(String(k.dropFirst())), store.workingCard(id) != nil { _ = store.archiveCard(id) }
        }
        base=snapshot(store,projects)
        try JSONEncoder().encode(base!).write(to:saved,options:.atomic)
        modified=stamp
        if let conflicts=response["conflicts"] as? [[String:String]], !conflicts.isEmpty {
            store.error="Одновременные правки. Сохранена первая версия поля. Оба варианта записаны в Exchange/conflicts.jsonl."
        }
    }
}
